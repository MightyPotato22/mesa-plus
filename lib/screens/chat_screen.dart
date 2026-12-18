import 'merge_chats_screen.dart';
import 'phone_screen.dart';
import 'history_import_screen.dart';
import '../core/reactions.dart';
import '../core/reload_queue.dart';
import '../core/web_services.dart';
import 'package:mesaj_merkezi/l10n/l10n.dart';
import 'dart:async';
import 'dart:io';

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../ui/bidi.dart';
import '../l10n/stored_labels.dart';
import '../core/app_scope.dart';
import '../core/apps.dart';
import '../core/assistant.dart';
import '../core/bridge.dart';
import '../core/format.dart';
import '../core/device_inbox.dart';
import '../core/people.dart';
import 'sms_composer.dart';
import '../core/models.dart';
import '../core/presence.dart';
import '../core/settings.dart';
import '../core/smart_actions.dart';
import '../core/telegram.dart';
import '../ui/avatars.dart';
import '../ui/composer_actions.dart';
import '../ui/message_status.dart';
import '../ui/text_dialog.dart';
import '../ui/theme.dart';
import 'assistant_ui.dart';
import 'engagement.dart';
import 'media_gallery_screen.dart';
import 'media_viewer.dart';
import 'own_replies.dart';
import 'setup_checklist.dart';
import 'telegram_picker_sheet.dart';

/// Tek sohbetin (ya da bir kişinin tüm sohbetlerinin) mesajları; yazı,
/// fotoğraf, video, dosya ve sesli mesaj gönderme. Telegram'a doğrudan,
/// diğer uygulamalara bildirimin yanıt yoluyla ya da sohbet o uygulamada
/// hazır açılarak gönderilir.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.bridge,
    required this.conversation,
    this.members = const [],
    this.assistant,
  });

  final CoreBridge bridge;

  /// Yapay zekâ asistanı; verilmezse Claude (Ayarlar'daki anahtarla). Testlerde sahtesi.
  final Assistant? assistant;

  /// Açılan sohbet; kişi ekranında yanıtın varsayılan uygulaması.
  final Conversation conversation;

  /// Kişi ekranı: aynı kişinin farklı uygulamalardaki sohbetleri (en az iki).
  /// Mesajlar tek zaman çizgisinde birleşir; yanıt seçilen uygulamadan gider.
  final List<Conversation> members;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final _input = TextEditingController();
  final _inputFocus = FocusNode();
  List<Message> _messages = const [];
  int _messageLimit = 500;
  bool _hasEarlier = false;
  final _reload = ReloadQueue();
  Map<String, Map<String, ChatReaction>> _reactions = const {};

  /// Yanıtın gideceği sohbet (Gönder düğmesine basılı tutarak seçilir).
  late Conversation _active = preferredMember(_members);
  final _smsInput = TextEditingController();
  LinkedPhone? _phone;
  bool _refreshPhone = true;
  bool _viaSms = false;
  bool _smsBusy = false;
  bool _attaching = false;
  DateTime? _lastActivity;
  String get _displayName =>
      _isPerson ? _title : _phone?.person['name'] as String? ?? _title;
  bool get _multipleRoutes => _isPerson || _phone != null;
  bool get _routeLocked =>
      _sending ||
      _smsBusy ||
      _attaching ||
      _recordingSince != null ||
      _holdRecording;
  List<Conversation> get _routes => [..._members, ?_phone?.route];

  Future<void> _openPhone() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhoneScreen(
          bridge: widget.bridge,
          chat: _phone?.anchor ?? _active,
          members: _members,
          returnAfterLink: true,
        ),
      ),
    );
    await _reloadPhone();
  }

  Future<void> _reloadPhone() {
    _refreshPhone = true;
    return _load();
  }

  late ReplyMode _mode = _initialMode(_active);
  bool _sending = false;
  bool _showEmoji = false;
  StreamSubscription<String>? _changes;

  /// Ses kaydı sürüyor (başlangıç anı).
  DateTime? _recordingSince;
  Timer? _recordingTicker;

  /// Mikrofona basılı tutularak kaydediliyor (bırakınca gönderilir).
  bool _holdRecording = false;
  Future<void>? _recordingStarting;

  /// Telegram'a en son "yazıyor" bildirildiği an.
  DateTime _typingSent = DateTime(0);

  /// Bu sohbetin planlı mesajları.
  List<ScheduledMessage> _scheduled = const [];

  /// Şu an yazıya çevrilen sesli mesajlar.
  final Set<String> _transcribing = {};

  /// Bu ekranda az önce çevrilenler (liste yenilenene kadar).
  final Map<String, String> _transcripts = {};

  /// Yapay zekâ asistanı: şeridi yalnızca anahtar girildiyse görünür.
  late final Assistant _assistant =
      widget.assistant ??
      ClaudeAssistant(
        apiKey: widget.bridge.assistantKey,
        model: () => _assistantModel,
        language: () => currentLanguage,
      );
  bool _assistantReady = false;
  List<String>? _suggestions;
  bool _suggesting = false;
  bool _rewriting = false;

  /// Açılırken okunmamış gelen mesaj sayısı (özet bunlara odaklanır).
  late final int _unreadAtOpen;

  /// WhatsApp yanıt servisi açık mı; bilinmiyorsa null (öneri de otomatik
  /// gönderim yazısı da gösterilmez).
  bool? _ownReplies;

  /// Telegram'da gizli okuma açık ("görüldü" gönderilmez).
  bool _telegramGhost = false;

  /// Ayarlar (birleşik bildirim, kendi bildirimi kalanlar): öneri bandı için.
  AppSettings? _settings;

  String get _key => _active.key;

  late List<Conversation> _members = widget.members.length > 1
      ? widget.members
      : [widget.conversation];
  bool get _isPerson => _members.length > 1;
  late Set<String> _memberKeys = {for (final m in _members) m.key};

  /// Kişi ekranında: mesaj kimliği → geldiği uygulama (balonda gösterilir).
  Map<String, String> _sourceOf = const {};

  late String _title = _isPerson
      ? (widget.conversation.personName ?? widget.conversation.title)
      : widget.conversation.title;

  Future<void> _mergeChats() async {
    _inputFocus.unfocus();
    if (_showEmoji) setState(() => _showEmoji = false);
    final merged = await showMergeChats(
      context,
      widget.bridge,
      anchor: _active,
    );
    if (!mounted || merged == null) return;
    final oldKeys = _memberKeys;
    // Keep both the draft and its original destination, even if a newer
    // message arrived in a different app during selection.
    setState(() {
      _members = merged.members;
      _title = merged.name;
      _memberKeys = {for (final c in _members) c.key};
      _active = _members.firstWhere((c) => c.key == _active.key);
      _suggestions = null;
    });
    _setActive(_foreground);
    for (final key in _memberKeys.difference(oldKeys)) {
      if (isTelegramKey(key)) widget.bridge.telegramLoadHistory(key);
    }
    _loadOwnReplies();
    await _reloadPhone();
  }

  static ReplyMode _initialMode(Conversation c) => c.key.startsWith('local:')
      ? ReplyMode.source
      : MessagingApp.isWeb(c.packageName)
      ? ReplyMode.web
      : c.canReply
      ? ReplyMode.direct
      : ReplyMode.app;

  /// Bu sohbet (kişi ekranında kişinin tüm sohbetleri) açıkken bildirimi
  /// gösterilmez.
  void _setActive(bool active) {
    if (_isPerson) {
      widget.bridge.setActiveConversations(
        active ? _memberKeys.toList() : const [],
      );
    } else {
      widget.bridge.setActiveConversation(active ? _key : null);
    }
  }

  /// Gönderince kaynak uygulama açılıyor (yanıt yolu yok) ama "kendi
  /// bildirimi de kalsın" kapalı: tek dokunuşla açılması önerilir.
  bool _showKeepNudge(MessagingApp app) {
    final settings = _settings;
    final prefs = AppScope.maybeOf(context)?.prefs;
    final package = _active.packageName;
    return settings != null &&
        prefs != null &&
        _mode == ReplyMode.app &&
        !_telegram &&
        !MessagingApp.isWeb(package) &&
        settings.unifiedNotifications &&
        !settings.keepSourcePackages.contains(package) &&
        !prefs.keepNudgeDismissed.contains(package);
  }

  Future<void> _enableKeepSource() async {
    await keepSourceFor(widget.bridge, _active.packageName);
    final settings = await widget.bridge.settings();
    if (!mounted) return;
    setState(() => _settings = settings);
    _snack(
      tr(
        'Açıldı. Bu sohbetten yeni mesaj gelince yanıtlarınız {appName} açılmadan, doğrudan gider.',
        {'appName': _appName},
      ),
      long: true,
    );
  }

  bool _choosingRoute = false;
  bool get _hasSameService => _members.any(
    (m) => m.key != _key && MessagingApp.of(m.packageName).name == _appName,
  );

  String get _routeLabel =>
      _hasSameService ? '$_appName · ${_active.title}' : _appName;

  Future<void> _pickRoute() async {
    if (_routeLocked || !_multipleRoutes || _choosingRoute) return;
    final active = _viaSms ? _phone!.route : _active;
    final routes = _routes;
    final canSchedule = !_viaSms && _canAttach && _input.text.trim().isNotEmpty;
    _choosingRoute = true;
    try {
      final result =
          await showModalBottomSheet<({Conversation? route, bool schedule})>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            builder: (ctx) => SafeArea(
              top: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * .72,
                ),
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 8),
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        20,
                        4,
                        20,
                        8,
                      ),
                      child: Text(
                        tr('Yanıt:'),
                        style: Theme.of(ctx).textTheme.titleMedium,
                      ),
                    ),
                    for (final m in routes)
                      ListTile(
                        key: ValueKey('route-${m.key}'),
                        leading: AppIcon(packageName: m.packageName, size: 24),
                        title: Text(MessagingApp.of(m.packageName).name),
                        subtitle: Text(
                          m.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: m.key == active.key
                            ? const Icon(Icons.check_rounded)
                            : null,
                        onTap: () =>
                            Navigator.pop(ctx, (route: m, schedule: false)),
                      ),
                    if (canSchedule) ...[
                      const Divider(height: 12, indent: 16, endIndent: 16),
                      ListTile(
                        leading: const Icon(Icons.schedule_outlined),
                        title: Text(tr('Zamanla')),
                        subtitle: Text(_routeLabel),
                        onTap: () =>
                            Navigator.pop(ctx, (route: null, schedule: true)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
      if (!mounted || result == null || _routeLocked) return;
      if (result.schedule) {
        if (!_viaSms && _key == active.key && canSchedule) await _schedule();
        return;
      }
      final current = _routes
          .where((m) => m.key == result.route?.key)
          .firstOrNull;
      if (current != null) _select(current);
    } finally {
      _choosingRoute = false;
    }
  }

  /// Kişi ekranında yanıtın gideceği uygulamayı değiştirir.
  void _select(Conversation member) {
    if (_routeLocked) return;
    if (member.packageName == smsPackage) {
      setState(() {
        _viaSms = true;
        _showEmoji = false;
      });
      return;
    }
    if (member.key == _active.key && !_viaSms) return;
    setState(() {
      _viaSms = false;
      _active = member;
      _suggestions = null;
      _mode = _initialMode(member);
      _shareKinds = null;
    });
    _load();
    _loadShareKinds();
  }

  bool get _telegram => isTelegramKey(_key);

  /// Fotoğraf, video, ses gönderilebilir mi (web servislerinde sayfadan).
  bool get _canAttach => _mode == ReplyMode.direct || _mode == ReplyMode.app;

  /// Kaynak uygulamanın paylaşımla kabul ettiği türler (photo, video, voice,
  /// file); null: bilinmiyor ya da Telegram (hepsi gider).
  Set<String>? _shareKinds;

  bool _accepts(String kind) =>
      _telegram || (_shareKinds?.contains(kind) ?? true);

  /// Instagram gibi ses ya da belge almayan uygulamada o düğmeler gizlenir.
  Future<void> _loadShareKinds() async {
    final package = _active.packageName;
    if (_telegram || MessagingApp.isWeb(package)) return;
    try {
      final kinds = await widget.bridge.shareKinds(package);
      if (mounted && _active.packageName == package) {
        setState(() => _shareKinds = kinds);
      }
    } catch (_) {
      // Eski yerel taraf ya da test: hepsi gösterilir.
    }
  }

  @override
  void initState() {
    super.initState();
    _changes = widget.bridge.changes.listen((key) {
      if (key == deviceChanged) {
        _reloadPhone();
      } else if (_memberKeys.contains(key)) {
        _load();
      }
    });
    _input.addListener(_onInputChanged);
    WidgetsBinding.instance.addObserver(this);
    _load();
    _loadShareKinds();
    _loadOwnReplies();
    _unreadAtOpen = widget.conversation.unread;
    _loadAssistant();
    _setActive(true);
    // Telegram sohbetlerinde son mesajlar sunucudan indirilir; gelince
    // değişiklik olayı listeyi yeniler.
    for (final key in _memberKeys) {
      if (isTelegramKey(key)) widget.bridge.telegramLoadHistory(key);
    }
    widget.bridge
        .settings()
        .then((s) {
          if (mounted) {
            setState(() {
              _telegramGhost = s.telegramGhostRead;
              _settings = s;
            });
          }
        })
        .catchError((_) {});
  }

  /// Burada okumak karşı tarafa "görüldü" göndermiyor mu.
  bool get _readsSilently =>
      _telegram ? _telegramGhost : _mode != ReplyMode.web;

  /// Uygulama arka plandayken sohbet "açık" sayılmaz: yeni mesajlar bildirim
  /// gösterir ve okunmamış kalır. Ön plana dönünce yeniden açık sayılır.
  bool _foreground = true;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    _foreground = foreground;
    _setActive(foreground);
    if (foreground) {
      _reloadPhone();
      _confirmHandoff();
      _loadOwnReplies();
      _loadAssistant();
    }
  }

  /// Asistan şeridi yalnızca Claude API anahtarı girildiyse görünür.
  Future<void> _loadAssistant() async {
    bool ready;
    if (widget.assistant != null) {
      ready = true;
    } else {
      try {
        ready = await widget.bridge.assistantHasKey();
      } catch (_) {
        ready = false;
      }
    }
    if (mounted && ready != _assistantReady) {
      setState(() => _assistantReady = ready);
    }
  }

  String get _assistantModel =>
      (mounted ? AppScope.maybeOf(context)?.prefs.assistantModel : null) ??
      defaultAssistantModel;

  AssistantChat _assistantChat() => AssistantChat(
    title: _title,
    appName: _appName,
    isGroup: _active.isGroup && !_isPerson,
    messages: _messages
        .where(
          (m) =>
              _memberKeys.contains(m.conversationKey) ||
              m.conversationKey == null,
        )
        .toList(),
    unread: _unreadAtOpen,
  );

  /// Sıradaki mesaj için üç kısa öneri; dokununca kutuya yazılır.
  Future<void> _suggestReplies() async {
    if (_suggesting) return;
    setState(() => _suggesting = true);
    try {
      final replies = await _assistant.suggestReplies(_assistantChat());
      if (mounted) setState(() => _suggestions = replies);
    } catch (e) {
      _snack(assistantErrorText(e), long: true);
    } finally {
      if (mounted) setState(() => _suggesting = false);
    }
  }

  void _useSuggestion(String reply) {
    _input.text = reply;
    _input.selection = TextSelection.collapsed(offset: reply.length);
    setState(() => _suggestions = null);
    _inputFocus.requestFocus();
  }

  Future<void> _summarize() => showAssistantResult(
    context,
    title: tr('{title} sohbetinin özeti', {'title': _title}),
    modelName: assistantModels[_assistantModel] ?? 'Claude',
    run: (onText) => _assistant.summarize(_assistantChat(), onText: onText),
  );

  Future<void> _askChat() async {
    final question = await showTextDialog(
      context,
      title: tr('Sohbete sor'),
      confirmLabel: tr('Sor'),
      hint: tr('Örn. Ne zaman buluşuyorduk?'),
      maxLines: 3,
    );
    if (question == null || question.trim().isEmpty || !mounted) return;
    await showAssistantResult(
      context,
      title: question.trim(),
      modelName: assistantModels[_assistantModel] ?? 'Claude',
      run: (onText) =>
          _assistant.ask(_assistantChat(), question, onText: onText),
    );
  }

  /// Yazılanı düzeltir; öneri ancak onaylanırsa kutuya yazılır.
  Future<void> _rewriteDraft() async {
    final draft = _input.text.trim();
    if (draft.isEmpty || _rewriting) return;
    final mode = await pickRewriteMode(context);
    if (mode == null || !mounted) return;
    setState(() => _rewriting = true);
    try {
      final text = await _assistant.rewrite(_assistantChat(), draft, mode);
      if (!mounted) return;
      // Soru açıkken arkada gösterge dönmesin.
      setState(() => _rewriting = false);
      if (await confirmRewrite(context, text) && mounted) {
        _input.text = text;
        _input.selection = TextSelection.collapsed(offset: text.length);
      }
    } catch (e) {
      _snack(assistantErrorText(e), long: true);
    } finally {
      if (mounted && _rewriting) setState(() => _rewriting = false);
    }
  }

  /// WhatsApp sohbetinde: oradan yazılan yanıtlar OneChat'e ekleniyor mu.
  Future<void> _loadOwnReplies() async {
    if (!_members.any((m) => ownReplyPackages.contains(m.packageName))) return;
    final on = await ownRepliesEnabled(widget.bridge);
    if (mounted && on != _ownReplies) setState(() => _ownReplies = on);
  }

  /// Yanıt servisi açık: WhatsApp'ta hazır açılan mesajı kendisi gönderir.
  bool get _autoSends =>
      _ownReplies == true && ownReplyPackages.contains(_active.packageName);

  bool _showOwnRepliesNudge(MessagingApp app) =>
      _ownReplies == false &&
      ownReplyPackages.contains(_active.packageName) &&
      !_showKeepNudge(app) &&
      !(AppScope.maybeOf(context)?.prefs.ownRepliesNudgeDismissed ?? true);

  /// Kaynak uygulamada gönderilmek üzere açılan son mesaj: (sohbet, kayıt, metin).
  (String, String, String)? _handoff;

  /// Kullanıcı mesajı kaynak uygulamada gönderecek: sohbet geçmişi eksik
  /// kalmasın diye buraya da yazılır. Uygulama açılmadan önce yazılır ki
  /// yanıt servisi hızlıca gönderip OneChat'e döndüğünde kayıt hazır olsun.
  Future<String?> _recordHandoff(String key, String text) async {
    try {
      return await widget.bridge.recordSentViaApp(key, text);
    } catch (_) {
      // Eski yerel taraf ya da test: kaydedilmez.
      return null;
    }
  }

  Future<void> _confirmHandoff() async {
    final handoff = _handoff;
    if (handoff == null || !mounted) return;
    _handoff = null;
    final (key, id, text) = handoff;
    // Yanıt servisi WhatsApp'ta Gönder'e kendisi bastı mı.
    String? result;
    try {
      result = await widget.bridge.autoSendResult(key);
    } catch (_) {
      // Eski yerel taraf ya da test.
    }
    if (!mounted) return;
    if (result == 'sent') return;
    if (result == 'failed') {
      // Gitmeyen mesaj geçmişten kalkar, yazma alanına geri konur.
      try {
        await widget.bridge.deleteMessage(key, id);
      } catch (_) {}
      if (!mounted) return;
      if (_input.text.trim().isEmpty) _input.text = text;
      _snack(
        tr('WhatsApp\'ta gönderilemedi; mesajınız yazma alanında.'),
        long: true,
      );
      return;
    }
    // A handoff can be removed from its message menu, even after restart.
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _setActive(false);
    _changes?.cancel();
    _recordingTicker?.cancel();
    if (_recordingSince != null) widget.bridge.stopRecording(cancel: true);
    _smsInput.dispose();
    _input.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  void _onInputChanged() {
    setState(() {});
    // Telegram'da karşı taraf "yazıyor…" görsün (en fazla 4 sn'de bir).
    if (_telegram && _input.text.isNotEmpty) {
      final now = DateTime.now();
      if (now.difference(_typingSent) > const Duration(seconds: 4)) {
        _typingSent = now;
        widget.bridge.telegramTyping(_key).catchError((_) {});
      }
    }
  }

  Future<void> _load() => _reload.run(_readChat);

  Future<void> _readChat() async {
    if (!mounted) return;
    final limit = _messageLimit;
    final members = _members;
    final memberKeys = _memberKeys;
    Future<List<Message>> read(String key) => limit == 500
        ? widget.bridge.messages(key)
        : widget.bridge.recentMessages(key, limit);
    var hasEarlier = false;
    final timeline = ReactionTimeline();
    final messages = timeline.messages;
    final sources = <String, String>{};
    final reloadPhone = _refreshPhone;
    _refreshPhone = false;
    final phone = reloadPhone
        ? await LinkedPhone.read(widget.bridge, members)
        : _phone;
    if (!mounted || !identical(members, _members)) return;
    final lists = await Future.wait(members.map((m) => read(m.key)));
    if (!mounted || !identical(members, _members)) return;
    var latest = _active;
    DateTime? newest;
    void consider(Conversation route, DateTime time) {
      if (newest == null ||
          time.isAfter(newest!) ||
          (time == newest && route.key == _active.key)) {
        newest = time;
        latest = route;
      }
    }

    for (final (i, list) in lists.indexed) {
      final app = members[i];
      if (list.length == limit) hasEarlier = true;
      timeline.addConversation(list);
      if (list.isEmpty) consider(app, app.lastTime);
      for (final m in list) {
        sources[m.id] = app.packageName;
        consider(app, m.time);
      }
    }
    if (phone != null) {
      for (final m in phone.messages) {
        messages.add(m);
        sources[m.id] = smsPackage;
        consider(phone.route, m.time);
      }
    }
    if (_isPerson || phone != null) {
      messages.sort((a, b) => a.time.compareTo(b.time));
    }
    // A user choice survives read receipts, pagination, and provider refreshes.
    // Never redirect a draft, a recording or a send that's already in flight.
    final fresh = _lastActivity == null || newest!.isAfter(_lastActivity!);
    if (fresh) _lastActivity = newest;
    final switchRoute =
        fresh &&
        !_routeLocked &&
        !_choosingRoute &&
        !_showEmoji &&
        _input.text.isEmpty &&
        _smsInput.text.isEmpty;
    final changedApp = switchRoute && !isDevice(latest) && latest.key != _key;
    if (phone?.person['token'] != _phone?.person['token']) _smsInput.clear();
    setState(() {
      _phone = phone;
      if (phone == null) _viaSms = false;
      if (switchRoute) _viaSms = latest.packageName == smsPackage;
      if (changedApp) {
        _active = latest;
        _mode = _initialMode(latest);
        _shareKinds = null;
        _suggestions = null;
      }
    });
    if (changedApp) _loadShareKinds();
    final active = _active;
    var mode = _mode;
    if (active.key.startsWith('local:')) {
      mode = ReplyMode.source;
    } else {
      try {
        mode = await widget.bridge.replyMode(active);
      } catch (_) {
        // Eski yerel taraf ya da test: yalnızca doğrudan yanıt bilinir.
        mode = await widget.bridge.canReply(active.key)
            ? ReplyMode.direct
            : mode;
      }
    }
    var scheduled = _scheduled;
    try {
      scheduled = [
        for (final key in memberKeys)
          ...await widget.bridge.scheduledMessages(key: key),
      ]..sort((a, b) => a.at.compareTo(b.at));
    } catch (_) {
      // Eski yerel taraf ya da test.
    }
    // Arka plandayken gelen mesaj okunmuş sayılmasın.
    for (final key in memberKeys) {
      if (!mounted || !_foreground || !identical(members, _members)) break;
      await widget.bridge.markRead(key);
    }
    if (!mounted || limit != _messageLimit || !identical(members, _members)) {
      return;
    }
    setState(() {
      _hasEarlier = hasEarlier && limit < 5500;
      _messages = messages;
      _reactions = timeline.byTarget;
      _sourceOf = sources;
      // Bu sırada başka uygulama seçildiyse onun kipi ayrıca yüklenir.
      if (identical(active, _active)) _mode = mode;
      _scheduled = scheduled;
    });
  }

  // In a merged conversation the active composer can point at a different service.
  String? _reactionKey(Message m) {
    final key = m.conversationKey ?? (_isPerson ? null : _key);
    if (m.deleted || m.pending || m.failed || !_memberKeys.contains(key)) {
      return null;
    }
    return key;
  }

  final _reacting = <String>{};

  Future<void> _react(Message m, String key, String choice) async {
    if (!_reacting.add(m.id)) return;
    try {
      final remote = isTelegramKey(key);
      final emoji = choice == 'moreEmoji'
          ? await showModalBottomSheet<String>(
              context: context,
              isScrollControlled: true,
              useSafeArea: true,
              builder: (context) => SafeArea(
                child: EmojiPicker(
                  onEmojiSelected: (_, value) =>
                      Navigator.pop(context, value.emoji),
                  config: const Config(height: 300),
                ),
              ),
            )
          : choice.substring('react:'.length);
      if (!mounted || emoji == null) return;
      final remove = emoji == m.ownReaction;
      if (remote) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(tr('Telegram’da tepki ver')),
            content: Text(
              emoji,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 44),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('Vazgeç')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(remove ? tr('Kaldır') : tr('Gönder')),
              ),
            ],
          ),
        );
        if (!mounted || confirmed != true) return;
      }
      final ok = await widget.bridge.reactToMessage(
        key,
        m.id,
        emoji,
        remove: remove,
        telegram: remote,
      );
      if (!mounted) return;
      if (!ok) {
        _snack(tr('Tepki kaydedilemedi.'));
        return;
      }
      await _load();
    } catch (_) {
      if (mounted) _snack(tr('Tepki kaydedilemedi.'));
    } finally {
      _reacting.remove(m.id);
    }
  }

  /// Mesaja basılı tutunca: kaydet / kaydedilenlerden çıkar, kopyala, çevir.
  /// Küçük ekranda ya da büyük yazıda seçenekler kaydırılır.
  Future<void> _messageActions(Message m) async {
    final key = _reactionKey(m);
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (key != null)
                _ReactionChoices(
                  telegram: isTelegramKey(key),
                  selected: m.ownReaction,
                ),
              if (m.handoff)
                ListTile(
                  leading: const Icon(Icons.undo_rounded),
                  title: Text(tr('Gönderilmedi')),
                  subtitle: Text(tr('Mesajınız bu sohbete de kaydedildi.')),
                  onTap: () => Navigator.of(context).pop('undoHandoff'),
                ),
              if (m.failed) ...[
                ListTile(
                  leading: const Icon(Icons.refresh_rounded),
                  title: Text(tr('Tekrar gönder')),
                  subtitle: Text(m.sendError ?? tr('Mesaj gönderilemedi')),
                  onTap: () => Navigator.of(context).pop('resend'),
                ),
                ListTile(
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  title: Text(tr('Sil')),
                  subtitle: Text(tr('Karşı tarafa hiç gitmedi')),
                  onTap: () => Navigator.of(context).pop('deleteFailed'),
                ),
                const Divider(height: 8),
              ],
              ListTile(
                leading: Icon(
                  m.starred
                      ? Icons.bookmark_remove_outlined
                      : Icons.bookmark_add_outlined,
                ),
                title: Text(
                  m.starred ? tr('Kaydedilenlerden çıkar') : tr('Kaydet'),
                ),
                subtitle: m.starred
                    ? null
                    : Text(tr('Tüm uygulamalardan kaydedilenler tek listede')),
                onTap: () => Navigator.of(context).pop('star'),
              ),
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: Text(tr('Kopyala')),
                onTap: () => Navigator.of(context).pop('copy'),
              ),
              if (key != null && !isTelegramKey(key))
                ListTile(
                  leading: const Icon(Icons.open_in_new_rounded),
                  title: Text(
                    tr('{name} uygulamasında aç', {
                      'name': MessagingApp.of(_memberOf(m).packageName).name,
                    }),
                  ),
                  onTap: () => Navigator.of(context).pop('source'),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (key != null && (choice == 'moreEmoji' || choice.startsWith('react:'))) {
      await _react(m, key, choice);
      return;
    }
    switch (choice) {
      case 'undoHandoff':
        await widget.bridge.deleteMessage(_memberOf(m).key, m.id);
        await _load();
      case 'source':
        if (!await widget.bridge.openInSourceApp(_memberOf(m))) {
          _snack(tr('Uygulama açılamadı.'));
        }
      case 'star':
        await widget.bridge.starMessage(m.id, !m.starred);
        _snack(
          m.starred ? tr('Kaydedilenlerden çıkarıldı.') : tr('Kaydedildi ⭐'),
        );
        await _load();
      case 'copy':
        await Clipboard.setData(ClipboardData(text: m.text));
        _snack(tr('Kopyalandı.'));
      case 'resend':
        final ok = await widget.bridge.telegramResend(m.id);
        if (!ok) _snack(tr('Gönderilemedi. Bağlantıyı kontrol edin.'));
        await _load();
      case 'deleteFailed':
        await widget.bridge.telegramDeleteFailed(m.id);
        await _load();
    }
  }

  /// Gönder düğmesine basılı tutunca: mesajı ileri bir zamana planlar.
  Future<void> _schedule() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    final at = await pickLaterTime(context, title: tr('Ne zaman gönderilsin?'));
    if (at == null) return;
    await widget.bridge.scheduleMessage(_key, text, at);
    _input.clear();
    final when = formatWhen(at, DateTime.now());
    if (_telegram) {
      _snack(tr('⏰ {when} Telegram\'dan gönderilecek.', {'when': when}));
    } else if (_mode == ReplyMode.direct) {
      _snack(tr('⏰ {when} kendiliğinden gönderilecek.', {'when': when}));
    } else {
      _snack(
        tr(
          '⏰ {when} bildirim gelecek: dokununca {appName} mesaj yazılmış olarak açılır, ➤ ile gönderirsiniz. {viaAppNote}',
          {'when': when, 'appName': _appName, 'viaAppNote': _viaAppNote},
        ),
        long: true,
      );
    }
    await _load();
  }

  /// Bildirimin yanıt yolu yokken planlı mesajın nasıl gideceği.
  static String get _viaAppNote =>
      tr('O zamana kadar bu sohbetten yeni mesaj gelirse kendiliğinden gider.');

  Future<void> _showScheduled() async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                tr('Planlı mesajlar'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            for (final m in _scheduled)
              ListTile(
                leading: const Icon(Icons.schedule_send_outlined),
                title: Text(
                  localizeStored(m.text),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(formatWhen(m.at, DateTime.now())),
                trailing: IconButton(
                  onPressed: () async {
                    await widget.bridge.cancelScheduled(m.id);
                    if (context.mounted) Navigator.of(context).pop();
                  },
                  icon: const Icon(Icons.close_rounded),
                  tooltip: tr('İptal et'),
                ),
              ),
            if (!_telegram && _mode != ReplyMode.direct)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
                child: Text(
                  tr(
                    '{appName} bu sohbet için şu an doğrudan gönderme yolu vermiyor: zamanı gelince bildirime dokunup {appName} içinde gönderirsiniz. {viaAppNote}',
                    {'appName': _appName, 'viaAppNote': _viaAppNote},
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
    await _load();
  }

  void _snack(String text, {bool long = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          duration: Duration(seconds: long ? 8 : 4),
        ),
      );
  }

  String get _appName => MessagingApp.of(_active.packageName).name;

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _suggestions = null;
    });
    try {
      if (_mode == ReplyMode.direct) {
        try {
          await widget.bridge.sendReply(_key, text);
          _input.clear();
          return;
        } on NoReplyActionException {
          // Yanıt yolu kapandı (bildirim gitti): uygulamada hazır açılır.
          if (mounted) setState(() => _mode = ReplyMode.app);
          if (_telegram) {
            _snack(tr('Telegram bağlantısı açık değil.'));
            return;
          }
        }
      }
      if (_mode == ReplyMode.app) {
        final key = _active.key;
        // Kayıt ile WhatsApp'ın açılması birlikte başlar (kayıt önce çağrılır).
        final saving = _recordHandoff(key, text);
        final opened = await widget.bridge.sendViaApp(_active, text);
        final id = await saving;
        if (opened) {
          _input.clear();
          if (id != null) _handoff = (key, id, text);
        } else {
          if (id != null) {
            try {
              await widget.bridge.deleteMessage(key, id);
            } catch (_) {}
          }
          _snack(tr('{appName} açılamadı.', {'appName': _appName}));
        }
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendMedia(List<OutgoingMedia> items, {String? caption}) async {
    final result = await widget.bridge.sendMedia(
      _active,
      items,
      caption: caption,
    );
    switch (result) {
      case 'sent':
        return;
      case 'shared':
        _snack(
          tr('{appName} açıldı; göndermek için orada ➤ düğmesine dokunun.', {
            'appName': _appName,
          }),
        );
      case 'unsupported':
        _snack(
          tr('{appName} dışarıdan {kind} kabul etmiyor.', {
            'appName': _appName,
            'kind': _kindLabel(items.first).toLowerCase(),
          }),
        );
      default:
        _snack(tr('Gönderilemedi.'));
    }
  }

  static String _kindLabel(OutgoingMedia m) => switch (m.kind) {
    'photo' => tr('Fotoğraf'),
    'video' => tr('Video'),
    'voice' => tr('Sesli mesaj'),
    _ => tr('Dosya'),
  };

  Future<void> _attach() async {
    if (_routeLocked) return;
    setState(() => _attaching = true);
    try {
      await _chooseAttachment();
    } finally {
      if (mounted) setState(() => _attaching = false);
    }
  }

  Future<void> _chooseAttachment() async {
    _inputFocus.unfocus();
    setState(() => _showEmoji = false);
    final replies =
        AppScope.maybeOf(context)?.prefs.quickReplies ?? const <String>[];
    final destination = _active;
    final source = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => _AttachSheet(
        history:
            !destination.isGroup &&
            const {
              'com.whatsapp',
              'com.whatsapp.w4b',
            }.contains(destination.packageName),
        quickReplies: replies.isNotEmpty && _input.text.isEmpty,
        telegram: _telegram,
        media: _accepts('photo') || _accepts('video'),
        camera: _accepts('photo'),
        files: _accepts('file'),
      ),
    );
    if (source == null || !mounted) return;
    if (source == 'history') {
      final count = await Navigator.push<int>(
        context,
        MaterialPageRoute(
          builder: (_) =>
              HistoryImportScreen(bridge: widget.bridge, chat: destination),
        ),
      );
      if (count != null && mounted) {
        _snack(tr('{count} mesaj içe aktarıldı.', {'count': count}));
        await _load();
      }
      return;
    }
    if (source == 'quick') return _pickQuickReply(replies);
    if (source == 'telegram') return _openTelegramPicker();
    if (source == 'schedule') {
      await _scheduleWithPrompt();
      return;
    }
    await _pickAndSend(source);
  }

  /// Yazma alanı boşsa önce planlanacak mesaj istenir.
  Future<void> _scheduleWithPrompt() async {
    if (_input.text.trim().isEmpty) {
      final text = await showTextDialog(
        context,
        title: tr('Planlı mesaj'),
        confirmLabel: tr('Zaman seç'),
        hint: tr('Gönderilecek mesaj'),
        maxLines: 5,
      );
      if (text == null || text.trim().isEmpty || !mounted) return;
      _input.text = text.trim();
    }
    await _schedule();
  }

  Future<void> _pickAndSend(String source) async {
    final items = await widget.bridge.pickMedia(source);
    if (items.isEmpty || !mounted) return;
    final caption = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _SendPreviewSheet(
        items: items,
        packageName: _active.packageName,
        appName: _appName,
        direct: _telegram && _mode == ReplyMode.direct,
      ),
    );
    if (caption == null) return;
    await _sendMedia(items, caption: caption);
  }

  // ---- Sesli mesaj ----

  Future<void> _startRecording({bool hold = false}) async {
    if (_recordingSince != null) {
      // Basılı tutma algılanamadıysa (izin penceresi vb.) mikrofona dokunmak bitirir.
      if (_holdRecording) await _stopRecording(send: true);
      return;
    }
    _holdRecording = hold;
    if (!await widget.bridge.micPermission()) {
      _holdRecording = false;
      _snack(tr('Sesli mesaj için mikrofon izni gerekli.'));
      return;
    }
    if (!await widget.bridge.startRecording()) {
      _holdRecording = false;
      _snack(tr('Kayıt başlatılamadı.'));
      return;
    }
    HapticFeedback.mediumImpact();
    if (_telegram) widget.bridge.telegramTyping(_key).catchError((_) {});
    setState(() => _recordingSince = DateTime.now());
    _recordingTicker = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => setState(() {}),
    );
  }

  /// Basılı tutma bitti: kayıt henüz başlıyorsa önce başlaması beklenir.
  Future<void> _endHold({required bool send}) async {
    await _recordingStarting;
    if (_recordingSince != null && _holdRecording) {
      await _stopRecording(send: send);
    }
  }

  Future<void> _stopRecording({required bool send}) async {
    if (_recordingSince == null) return;
    _holdRecording = false;
    _recordingTicker?.cancel();
    _recordingTicker = null;
    setState(() => _recordingSince = null);
    final voice = await widget.bridge.stopRecording(cancel: !send);
    if (!send) return;
    if (voice == null) {
      _snack(tr('Kayıt çok kısa.'));
      return;
    }
    await _sendMedia([voice]);
  }

  Future<void> _openInApp() async {
    final opened = await widget.bridge.openInSourceApp(_active);
    if (!opened) _snack(tr('Uygulama açılamadı.'));
  }

  /// Mesajın geldiği sohbet (kişi ekranında o uygulamanınki).
  Conversation _memberOf(Message m) {
    final exact = _members.where((c) => c.key == m.conversationKey).firstOrNull;
    if (exact != null) return exact;
    final source = _sourceOf[m.id];
    if (source == null) return _active;
    return _members.firstWhere(
      (c) => c.packageName == source,
      orElse: () => _active,
    );
  }

  void _openMedia(Message message) {
    if (message.mediaOnlyInSourceApp) {
      final member = _memberOf(message);
      if (member.key == _key) {
        _openInApp();
      } else {
        widget.bridge.openInSourceApp(member);
      }
      return;
    }
    // Sohbetteki diğer fotoğraf ve videolara sağa-sola kaydırılır.
    final gallery = _messages.where((m) => m.viewable).toList();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MediaViewer(
          bridge: widget.bridge,
          message: message,
          gallery: gallery.any((m) => m.id == message.id) ? gallery : const [],
          titleOf: (m) => m.outgoing ? tr('Siz') : (m.sender ?? _title),
          sourceAppOf: (m) {
            final member = _memberOf(m);
            return isTelegramKey(member.key)
                ? null
                : MessagingApp.of(member.packageName).name;
          },
          onOpenInApp: (m) => widget.bridge.openInSourceApp(_memberOf(m)),
        ),
      ),
    );
  }

  Future<void> _pickQuickReply(List<String> replies) async {
    final reply = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                tr('Hazır yanıtlar'),
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            for (final reply in replies)
              ListTile(
                leading: const Icon(Icons.bolt_outlined),
                title: Text(reply),
                onTap: () => Navigator.of(context).pop(reply),
              ),
          ],
        ),
      ),
    );
    if (reply == null || !mounted) return;
    _input.value = TextEditingValue(
      text: reply,
      selection: TextSelection.collapsed(offset: reply.length),
    );
    _inputFocus.requestFocus();
  }

  Future<void> _openTelegramPicker() async {
    _inputFocus.unfocus();
    setState(() => _showEmoji = false);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) =>
          TelegramPickerSheet(bridge: widget.bridge, conversationKey: _key),
    );
  }

  void _toggleEmoji() {
    if (_showEmoji) {
      setState(() => _showEmoji = false);
      _inputFocus.requestFocus();
    } else {
      _inputFocus.unfocus();
      setState(() => _showEmoji = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = MessagingApp.of(_active.packageName);
    final theme = Theme.of(context);
    // Emoji paneli açıkken geri tuşu önce paneli kapatır.
    return PopScope(
      canPop: !_showEmoji,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _showEmoji = false);
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          leadingWidth: 42,
          toolbarHeight: 28 + MediaQuery.textScalerOf(context).scale(32),
          shape: Border(
            bottom: BorderSide(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
            ),
          ),
          title: Row(
            children: [
              ConversationAvatar(
                title: _displayName,
                packageName: _active.packageName,
                avatarPath: _members
                    .map((m) => m.avatarPath)
                    .whereType<String>()
                    .firstOrNull,
                size: 40,
                showAppBadge: !_isPerson,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                    _PresenceLine(
                      conversationKey: _key,
                      appName: _hasSameService && !_viaSms
                          ? _routeLabel
                          : _multipleRoutes
                          ? {
                              for (final member in _routes)
                                MessagingApp.of(member.packageName).name,
                            }.join(' · ')
                          : app.name,
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            if (!_active.isGroup)
              IconButton(
                icon: const Icon(Icons.call_outlined),
                tooltip: tr('Telefon ve SMS'),
                onPressed: _routeLocked ? null : _openPhone,
              ),
            PopupMenuButton<_ChatAction>(
              tooltip: tr('Diğer'),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (choice) {
                switch (choice) {
                  case _ChatAction.contact:
                    _openPhone();
                  case _ChatAction.merge:
                    _mergeChats();
                  case _ChatAction.media:
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => MediaGalleryScreen(
                          bridge: widget.bridge,
                          title: _title,
                          members: _members,
                        ),
                      ),
                    );
                  case _ChatAction.open:
                    _openInApp();
                  case _ChatAction.receipts:
                    _snack(
                      _telegram
                          ? tr(
                              'Gizli okuma açık: Telegram\'da "görüldü" ve "yazıyor" gitmez.',
                            )
                          : tr(
                              'Burada okumak {name}\'ta "görüldü" göndermez. Yanıt verirseniz gider.',
                              {'name': app.name},
                            ),
                    );
                }
              },
              itemBuilder: (_) => [
                if (!_active.isGroup && !_active.archived)
                  PopupMenuItem(
                    value: _ChatAction.merge,
                    enabled: !_routeLocked,
                    child: Text(tr('Sohbetleri birleştir')),
                  ),
                if (!_active.isGroup && _phone == null)
                  PopupMenuItem(
                    value: _ChatAction.contact,
                    enabled: !_routeLocked,
                    child: Text(tr('Kişiyi bağla')),
                  ),
                PopupMenuItem(
                  value: _ChatAction.media,
                  child: Text(tr('Medya')),
                ),
                PopupMenuItem(
                  value: _ChatAction.open,
                  child: Text(
                    tr('{name} uygulamasında aç', {'name': app.name}),
                  ),
                ),
                if (_readsSilently)
                  PopupMenuItem(
                    value: _ChatAction.receipts,
                    child: Text(tr('Görüldü gönderilmez')),
                  ),
              ],
            ),
          ],
        ),
        body: Column(
          children: [
            if (_readsSilently &&
                !_telegram &&
                !(AppScope.maybeOf(context)?.prefs.ghostHintSeen ?? true))
              _GhostHint(
                appName: app.name,
                onDismiss: () async {
                  await AppScope.maybeOf(context)?.prefs.dismissGhostHint();
                  if (mounted) setState(() {});
                },
              ),
            Expanded(
              child: ColoredBox(
                color: AppTheme.backdrop(theme.colorScheme),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (theme.colorScheme.surface != Colors.black)
                      RepaintBoundary(
                        child: CustomPaint(
                          painter: _ChatPaper(
                            theme.colorScheme.onSurface.withValues(
                              alpha: theme.brightness == Brightness.dark
                                  ? .043
                                  : .05,
                            ),
                          ),
                        ),
                      ),
                    _messageList(app),
                  ],
                ),
              ),
            ),
            if (!_viaSms && _showKeepNudge(app))
              _KeepNudge(
                appName: app.name,
                onEnable: _enableKeepSource,
                onDismiss: () async {
                  await AppScope.maybeOf(
                    context,
                  )?.prefs.dismissKeepNudge(_active.packageName);
                  if (mounted) setState(() {});
                },
              ),
            if (!_viaSms && _showOwnRepliesNudge(app))
              OwnRepliesNudge(
                onEnable: () => enableOwnReplies(context, widget.bridge),
                onDismiss: () async {
                  await AppScope.maybeOf(
                    context,
                  )?.prefs.dismissOwnRepliesNudge();
                  if (mounted) setState(() {});
                },
              ),
            if (_viaSms)
              SafeArea(
                top: false,
                child: SmsComposer(
                  key: ValueKey(_phone!.route.key),
                  api: widget.bridge,
                  person: _phone!.person,
                  input: _smsInput,
                  onPick: _pickRoute,
                  refresh: _reloadPhone,
                  onBusy: (value) {
                    if (mounted) setState(() => _smsBusy = value);
                  },
                ),
              )
            else
              switch (_mode) {
                ReplyMode.direct || ReplyMode.app => _composer(app),
                _ => _noReplyNotice(app),
              },
          ],
        ),
      ),
    );
  }

  Widget _messageList(MessagingApp app) {
    return ValueListenableBuilder<Map<String, PresenceState>>(
      valueListenable: PresenceHub.instance,
      builder: (context, presence, _) {
        final typing = _members
            .map((m) => presence[m.key]?.typing)
            .whereType<String>()
            .firstOrNull;
        if (_messages.isEmpty && typing == null) {
          return Center(
            child: Text(
              tr('Bu sohbette henüz mesaj yok.'),
              style: TextStyle(color: Theme.of(context).colorScheme.outline),
            ),
          );
        }
        final now = DateTime.now();
        final extra = typing == null ? 0 : 1;
        return ListView.builder(
          reverse: true,
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
          itemCount: _messages.length + extra + (_hasEarlier ? 1 : 0),
          itemBuilder: (context, i) {
            if (extra == 1 && i == 0) return _TypingBubble(text: typing!);
            // Liste ters: i = 0 en yeni mesaj.
            final index = _messages.length - 1 - (i - extra);
            if (index < 0) {
              return Center(
                child: TextButton.icon(
                  icon: const Icon(Icons.history_rounded),
                  label: Text(tr('Önceki mesajları yükle')),
                  onPressed: () async {
                    if (!_hasEarlier) return;
                    setState(() {
                      _messageLimit += 500;
                      _hasEarlier = false;
                    });
                    await _load();
                  },
                ),
              );
            }
            final m = _messages[index];
            final previous = index > 0 ? _messages[index - 1] : null;
            final next = index < _messages.length - 1
                ? _messages[index + 1]
                : null;
            final newDay =
                previous == null || !isSameDay(previous.time, m.time);
            final groupStart =
                newDay ||
                previous.conversationKey != m.conversationKey ||
                previous.outgoing != m.outgoing ||
                previous.sender != m.sender ||
                previous.senderAvatarToken != m.senderAvatarToken ||
                m.time.difference(previous.time).inMinutes >= 5;
            final groupEnd =
                next == null ||
                !isSameDay(next.time, m.time) ||
                next.conversationKey != m.conversationKey ||
                next.outgoing != m.outgoing ||
                next.sender != m.sender ||
                next.senderAvatarToken != m.senderAvatarToken ||
                next.time.difference(m.time).inMinutes >= 5;
            final incomingGroup = _active.isGroup && !_isPerson && !m.outgoing;
            final block = Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _Bubble(
                  key: ValueKey(m.id),
                  message: m,
                  bridge: widget.bridge,
                  showSender:
                      _active.isGroup &&
                      !_isPerson &&
                      groupStart &&
                      !m.outgoing,
                  groupStart: groupStart,
                  groupEnd: groupEnd,
                  appName: app.name,
                  // Okundu bilgisini yalnızca Telegram verir.
                  sourcePackage: _multipleRoutes ? _sourceOf[m.id] : null,
                  onOpenMedia: () => _openMedia(m),
                  onLongPress: () {
                    if (_phone != null &&
                        m.conversationKey == _phone!.route.key) {
                      _openPhone();
                    } else {
                      _messageActions(m);
                    }
                  },
                ),
                if (m.ownReaction case final emoji?
                    when _reactionKey(m) != null)
                  Align(
                    alignment: m.outgoing
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: ActionChip(
                        key: ValueKey('own-reaction-${m.id}'),
                        visualDensity: VisualDensity.compact,
                        avatar: Icon(
                          isTelegramKey(_reactionKey(m)!)
                              ? Icons.done
                              : Icons.lock_outline,
                          size: 14,
                        ),
                        tooltip: isTelegramKey(_reactionKey(m)!)
                            ? tr('Telegram’da tepki ver')
                            : tr('Yalnızca OneChat’te'),
                        label: Text(
                          emoji,
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                        shape: const StadiumBorder(),
                        onPressed: () => _messageActions(m),
                      ),
                    ),
                  ),
                if (_reactions[m.id] case final reactions?)
                  _ReactionBar(
                    mine: m.outgoing,
                    reactions: reactions.values.toList(),
                  ),
                if (m.isVoice && !m.deleted)
                  VoiceTranscript(
                    text: m.transcript ?? _transcripts[m.id],
                    busy: _transcribing.contains(m.id),
                    mine: m.outgoing,
                    onTranscribe: () => _transcribe(m),
                  ),
                if (_smartActionsFor(m, now) case final smart
                    when smart.isNotEmpty && _sourceOf[m.id] != smsPackage)
                  SmartChips(
                    actions: smart,
                    mine: m.outgoing,
                    onTap: (action, remind) =>
                        _runSmart(m, action, remind: remind),
                  ),
              ],
            );
            return Column(
              children: [
                if (newDay) _DayChip(label: formatDayLabel(m.time, now)),
                if (incomingGroup)
                  Row(
                    textDirection: TextDirection.ltr,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 42,
                        child: groupStart
                            ? Padding(
                                padding: const EdgeInsets.only(
                                  top: 7,
                                  right: 10,
                                ),
                                child: _GroupSenderAvatar(message: m),
                              )
                            : null,
                      ),
                      Expanded(child: block),
                    ],
                  )
                else
                  block,
              ],
            );
          },
        );
      },
    );
  }

  /// Sesli mesajı telefonda yazıya çevirir. Gerekirse önce mikrofon izni
  /// (Android konuşma tanıma için istiyor) ve WhatsApp'ın ses klasörü istenir.
  Future<void> _transcribe(Message m) async {
    if (_transcribing.contains(m.id)) return;
    setState(() => _transcribing.add(m.id));
    try {
      var (text, error) = await widget.bridge.transcribe(m.id);
      if (error == 'MIC' && await widget.bridge.micPermission()) {
        (text, error) = await widget.bridge.transcribe(m.id);
      }
      if (error == 'NEED_FOLDER' && await _askVoiceFolder(m)) {
        (text, error) = await widget.bridge.transcribe(m.id);
      }
      if (!mounted) return;
      if (text != null) {
        setState(() => _transcripts[m.id] = text!);
        return;
      }
      _snack(switch (error) {
        'MIC' => tr(
          'Yazıya çevirmek için Android mikrofon izni istiyor; mikrofon kullanılmaz.',
        ),
        'NEED_FOLDER' => tr('WhatsApp ses klasörü seçilmedi.'),
        'NOT_FOUND' => tr(
          'Bu sesli mesajın dosyası telefonda bulunamadı. WhatsApp\'ta bir kez açıp indirin, sonra yeniden deneyin.',
        ),
        'NO_SPEECH' => tr('Sesli mesajda anlaşılır konuşma bulunamadı.'),
        'LANGUAGE' => tr(
          'Bu dilin konuşma paketi indiriliyor; biraz sonra yeniden deneyin.',
        ),
        'UNSUPPORTED' => tr(
          'Bu telefon sesli mesajı yazıya çeviremiyor (Android 13 gerekli).',
        ),
        'BUSY' => tr(
          'Başka bir sesli mesaj çevriliyor; az sonra yeniden deneyin.',
        ),
        _ => tr('Sesli mesaj yazıya çevrilemedi.'),
      }, long: true);
    } catch (_) {
      _snack(tr('Sesli mesaj yazıya çevrilemedi.'));
    } finally {
      if (mounted) setState(() => _transcribing.remove(m.id));
    }
  }

  /// WhatsApp'ın ses klasörüne bir kez izin: ne olduğunu anlatır, seçici o klasörde açılır.
  Future<bool> _askVoiceFolder(Message m) async {
    final package = _isPerson
        ? (_sourceOf[m.id] ?? _active.packageName)
        : _active.packageName;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.graphic_eq_rounded),
        title: Text(tr('WhatsApp sesli mesajları')),
        content: Text(
          tr(
            'WhatsApp sesli mesajları bildirime koymuyor, telefondaki kendi klasöründe saklıyor. Yazıya çevirmek için OneChat\'in o klasörü okuması gerekiyor.\n\nAçılan sayfada "Bu klasörü kullan"a, sonra "İzin ver"e dokunun. Ses telefondan çıkmaz; yazıya çevirme telefonda yapılır.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('Vazgeç')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('Klasörü seç')),
          ),
        ],
      ),
    );
    if (ok != true) return false;
    final picked = await widget.bridge.pickVoiceFolder(package);
    if (!picked && mounted) {
      _snack(
        tr(
          'Bu, WhatsApp\'ın sesli mesaj klasörü değil. "WhatsApp Voice Notes" klasörünü seçin.',
        ),
        long: true,
      );
    }
    return picked;
  }

  /// Mesajdaki işe yarar parçalar (kod, telefon, IBAN, tarih…). Silinmiş ve
  /// yalnızca medya etiketi olan mesajlarda aranmaz; kod 24 saat sonra önerilmez.
  List<SmartAction> _smartActionsFor(Message m, DateTime now) {
    if (m.deleted || m.mediaPath != null || m.isVoice) return const [];
    final found = findSmartActions(m.text, sentAt: m.time, now: now);
    if (now.difference(m.time) > const Duration(hours: 24)) {
      return found.where((a) => a.kind != SmartKind.code).toList();
    }
    return found;
  }

  Future<void> _runSmart(
    Message m,
    SmartAction action, {
    bool remind = false,
  }) async {
    switch (action.kind) {
      case SmartKind.code || SmartKind.iban || SmartKind.email:
        await Clipboard.setData(ClipboardData(text: action.value));
        _snack(tr('Kopyalandı'));
      case SmartKind.phone:
        await _openSmart('tel:${action.value}');
      case SmartKind.link || SmartKind.map:
        await _openSmart(action.value);
      case SmartKind.address:
        final q = Uri.encodeComponent(action.value);
        // Harita uygulaması yoksa tarayıcıda Google Haritalar.
        if (!await _tryOpen('geo:0,0?q=$q')) {
          await _openSmart(
            'https://www.google.com/maps/search/?api=1&query=$q',
          );
        }
      case SmartKind.when:
        if (remind) {
          await _remindAt(action);
        } else {
          await _addToCalendar(m, action);
        }
    }
  }

  Future<bool> _tryOpen(String uri) async {
    try {
      return await widget.bridge.openUri(uri);
    } catch (_) {
      return false;
    }
  }

  Future<void> _openSmart(String uri) async {
    if (!await _tryOpen(uri)) _snack(tr('Açılamadı.'));
  }

  Future<void> _addToCalendar(Message m, SmartAction action) async {
    final when = action.when!;
    final begin = action.allDay
        ? DateTime(when.year, when.month, when.day)
        : when;
    final end = action.allDay
        ? begin.add(const Duration(days: 1))
        : begin.add(const Duration(hours: 1));
    final firstLine = m.text.trim().split('\n').first;
    final title = firstLine.length > 60
        ? '${firstLine.substring(0, 60)}…'
        : firstLine;
    bool ok;
    try {
      ok = await widget.bridge.addToCalendar(
        title: title,
        description: '$_title · $_appName',
        begin: begin,
        end: end,
        allDay: action.allDay,
      );
    } catch (_) {
      ok = false;
    }
    if (!ok) _snack(tr('Takvim uygulaması bulunamadı.'));
  }

  /// Sohbet o an (saat belliyse yarım saat önce) hatırlatılır.
  Future<void> _remindAt(SmartAction action) async {
    final when = action.when!;
    final now = DateTime.now();
    var at = action.allDay
        ? DateTime(when.year, when.month, when.day, 9)
        : when.subtract(const Duration(minutes: 30));
    if (!at.isAfter(now)) {
      at = action.allDay ? now.add(const Duration(minutes: 1)) : when;
    }
    if (!at.isAfter(now)) return;
    try {
      await widget.bridge.snooze(_active.key, at);
    } catch (_) {
      _snack(tr('Hatırlatma kurulamadı.'));
      return;
    }
    final label = isSameDay(at, now)
        ? formatClock(at)
        : '${at.day.toString().padLeft(2, '0')}.${at.month.toString().padLeft(2, '0')} ${formatClock(at)}';
    _snack(tr('{time} için hatırlatma kuruldu', {'time': label}));
  }

  Widget _composer(MessagingApp app) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasText = _input.text.trim().isNotEmpty;
    final recording = _recordingSince;
    return Material(
      color: AppTheme.backdrop(scheme),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_scheduled.isNotEmpty && recording == null)
              InkWell(
                onTap: _showScheduled,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Row(
                    children: [
                      Icon(
                        Icons.schedule_send_outlined,
                        size: 16,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tr('{count} planlı mesaj · ilki {when}', {
                            'count': _scheduled.length,
                            'when': formatWhen(
                              _scheduled.first.at,
                              DateTime.now(),
                            ),
                          }),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            if (_mode == ReplyMode.app && recording == null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _autoSends
                            ? tr(
                                'Mesajınız {name} üzerinden, OneChat\'ten çıkmadan gönderilir.',
                                {'name': app.name},
                              )
                            : tr(
                                'Mesajınız {name}\'ta hazır açılır; orada ➤ ile gönderin.',
                                {'name': app.name},
                              ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (ownReplyPackages.contains(_active.packageName) &&
                        _ownReplies == false)
                      TextButton(
                        onPressed: () =>
                            enableOwnReplies(context, widget.bridge),
                        child: Text(tr('Otomatik gönder')),
                      ),
                  ],
                ),
              ),
            if (_assistantReady && recording == null)
              AssistantBar(
                hasText: hasText,
                suggestions: _suggestions,
                suggesting: _suggesting,
                rewriting: _rewriting,
                onSuggest: _suggestReplies,
                onSummarize: _summarize,
                onAsk: _askChat,
                onRewrite: _rewriteDraft,
                onUseSuggestion: _useSuggestion,
                onCloseSuggestions: () => setState(() => _suggestions = null),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              // Kayıt sırasında da satır aynı kalır: basılı tutulan mikrofon
              // düğmesi yerinden çıkarsa parmağın kalktığı algılanamaz.
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: recording != null
                        ? _RecordingStatus(
                            since: recording,
                            hold: _holdRecording,
                            onCancel: () => _stopRecording(send: false),
                          )
                        : Container(
                            decoration: BoxDecoration(
                              color: theme.brightness == Brightness.light
                                  ? Colors.white
                                  : scheme.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(26),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                IconButton(
                                  onPressed: _toggleEmoji,
                                  icon: Icon(
                                    _showEmoji
                                        ? Icons.keyboard_outlined
                                        : Icons.emoji_emotions_outlined,
                                  ),
                                  tooltip: _showEmoji
                                      ? tr('Klavye')
                                      : tr('Emoji'),
                                ),
                                Expanded(
                                  child: TextField(
                                    controller: _input,
                                    focusNode: _inputFocus,
                                    onTap: () {
                                      if (_showEmoji) {
                                        setState(() => _showEmoji = false);
                                      }
                                    },
                                    minLines: 1,
                                    maxLines: 5,
                                    textCapitalization:
                                        TextCapitalization.sentences,
                                    decoration: InputDecoration(
                                      hintText: tr('Mesaj yaz'),
                                      border: InputBorder.none,
                                      isDense: true,
                                      contentPadding: EdgeInsets.symmetric(
                                        vertical: 14,
                                      ),
                                    ),
                                  ),
                                ),
                                if (_canAttach)
                                  IconButton(
                                    onPressed: _attach,
                                    icon: const Icon(Icons.attach_file_rounded),
                                    tooltip: tr('Fotoğraf, video, dosya'),
                                  ),
                              ],
                            ),
                          ),
                  ),
                  const SizedBox(width: 6),
                  ComposerActions(
                    packageName: _active.packageName,
                    routeTitle: _routeLabel,
                    onPick: _multipleRoutes && !_routeLocked
                        ? _pickRoute
                        : null,
                    action: recording != null && !_holdRecording
                        ? SendAction(
                            tooltip: tr('Sesli mesajı gönder'),
                            onSend: () => _stopRecording(send: true),
                          )
                        : hasText || !_canAttach || !_accepts('voice')
                        ? SendAction(
                            tooltip: _multipleRoutes
                                ? tr('Gönder (basılı tutun: seçenekler)')
                                : tr('Gönder (basılı tutun: zamanla)'),
                            onSend: _routeLocked || !hasText ? null : _send,
                            onHold: _routeLocked
                                ? null
                                : _multipleRoutes
                                ? _pickRoute
                                : hasText
                                ? _schedule
                                : null,
                          )
                        : _MicButton(
                            recording: recording != null,
                            onTap: _startRecording,
                            onHoldStart: () => _recordingStarting =
                                _startRecording(hold: true),
                            onHoldEnd: () => _endHold(send: true),
                            onHoldCancel: () => _endHold(send: false),
                          ),
                  ),
                ],
              ),
            ),
            if (_showEmoji)
              EmojiPicker(
                textEditingController: _input,
                config: const Config(height: 280),
              ),
          ],
        ),
      ),
    );
  }

  Widget _noReplyNotice(MessagingApp app) => SafeArea(
    top: false,
    child: Container(
      width: double.infinity,
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _mode == ReplyMode.source
                ? tr('Yanıtlamak için kaynak uygulamayı açın.')
                : _mode == ReplyMode.web
                ? tr(
                    'Web servislerine yanıt, servisin kendi sayfasından yazılır.',
                  )
                : _telegram
                ? tr('Telegram bağlantısı açık değil.')
                : tr('{name} telefonda kurulu değil.', {'name': app.name}),
            textAlign: TextAlign.center,
          ),
          if (_active.packageName == 'ro.mercador' && _mode == ReplyMode.source)
            for (final service in WebRegistry.all.where(
              (s) => s.catalogId == 'olxro',
            ))
              TextButton.icon(
                onPressed: () => WebBridge().open(service.id),
                icon: const Icon(Icons.forum_outlined),
                label: Text(
                  tr('{name} · Web mesajları', {'name': service.name}),
                ),
              ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_multipleRoutes)
                IconButton(
                  key: const ValueKey('composer-service'),
                  tooltip: "${tr('Yanıt:')} $_routeLabel",
                  onPressed: _routeLocked ? null : _pickRoute,
                  icon: AppIcon(packageName: _active.packageName, size: 22),
                ),
              Flexible(
                child: TextButton.icon(
                  onPressed: _openInApp,
                  onLongPress: _multipleRoutes ? _pickRoute : null,
                  icon: const Icon(Icons.open_in_new_rounded),
                  label: Text(
                    _mode == ReplyMode.web
                        ? tr('{name} sayfasında yanıtla', {'name': app.name})
                        : tr('{name} uygulamasında aç', {'name': app.name}),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Başlığın altındaki satır: yazıyor > çevrimiçi > son görülme > uygulama adı.
class _PresenceLine extends StatelessWidget {
  const _PresenceLine({required this.conversationKey, required this.appName});

  final String conversationKey;
  final String appName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder<Map<String, PresenceState>>(
      valueListenable: PresenceHub.instance,
      builder: (context, presence, _) {
        final state = presence[conversationKey];
        final (text, color) = switch (state) {
          PresenceState(typing: final typing?) => (typing, AppTheme.online),
          PresenceState(online: true) => (tr('çevrimiçi'), AppTheme.online),
          PresenceState(lastSeen: final seen?) => (
            tr('son görülme {seen}', {'seen': _lastSeen(seen)}),
            theme.colorScheme.outline,
          ),
          _ => (appName, theme.colorScheme.onSurfaceVariant),
        };
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 150),
          child: Text(
            text,
            key: ValueKey(text),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              color: color,
              fontWeight: color == AppTheme.online ? FontWeight.w600 : null,
            ),
          ),
        );
      },
    );
  }

  static String _lastSeen(DateTime t) {
    final now = DateTime.now();
    if (isSameDay(t, now)) return tr('bugün {time}', {'time': formatClock(t)});
    if (isSameDay(t, now.subtract(const Duration(days: 1)))) {
      return tr('dün {time}', {'time': formatClock(t)});
    }
    return '${formatDayLabel(t, now)} ${formatClock(t)}';
  }
}

/// Ses kaydı sürerken yazma alanının içi: süre, iptal (basılı tutarken sola kaydırma).
class _RecordingStatus extends StatelessWidget {
  const _RecordingStatus({
    required this.since,
    required this.hold,
    required this.onCancel,
  });

  final DateTime since;
  final bool hold;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final elapsed = DateTime.now().difference(since);
    final label =
        '${elapsed.inMinutes}:${(elapsed.inSeconds % 60).toString().padLeft(2, '0')}';
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: onCancel,
            icon: Icon(
              Icons.delete_outline_rounded,
              color: scheme.onSurfaceVariant,
            ),
            tooltip: tr('Kaydı sil'),
          ),
          // Yanıp sönen kayıt noktası.
          TweenAnimationBuilder<double>(
            key: ValueKey(elapsed.inSeconds),
            tween: Tween(begin: 1, end: 0.3),
            duration: const Duration(milliseconds: 900),
            builder: (_, v, _) => Opacity(
              opacity: v,
              child: Icon(
                Icons.radio_button_checked_rounded,
                color: scheme.onSurface,
                size: 14,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              hold ? tr('◀ İptal için kaydırın') : 'Kaydediliyor…',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

/// Mikrofon: dokununca kayıt başlar (gönder düğmesiyle biter); WhatsApp'taki
/// gibi basılı tutunca kaydeder, bırakınca gönderir, sola kaydırınca iptal eder.
class _MicButton extends StatefulWidget {
  const _MicButton({
    required this.recording,
    required this.onTap,
    required this.onHoldStart,
    required this.onHoldEnd,
    required this.onHoldCancel,
  });

  final bool recording;
  final VoidCallback onTap;
  final VoidCallback onHoldStart;
  final VoidCallback onHoldEnd;
  final VoidCallback onHoldCancel;

  @override
  State<_MicButton> createState() => _MicButtonState();
}

class _MicButtonState extends State<_MicButton> {
  bool _cancelled = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tr('Sesli mesaj: dokunun ya da basılı tutun'),
      child: GestureDetector(
        onTap: widget.onTap,
        onLongPressStart: (_) {
          _cancelled = false;
          HapticFeedback.mediumImpact();
          widget.onHoldStart();
        },
        onLongPressMoveUpdate: (details) {
          if (!_cancelled && details.offsetFromOrigin.dx < -90) {
            _cancelled = true;
            HapticFeedback.lightImpact();
            widget.onHoldCancel();
          }
        },
        onLongPressEnd: (_) {
          if (!_cancelled) widget.onHoldEnd();
        },
        behavior: HitTestBehavior.opaque,
        child: SizedBox.square(
          dimension: 48,
          child: AnimatedScale(
            scale: widget.recording ? 1.12 : 1,
            duration: const Duration(milliseconds: 150),
            child: Icon(
              Icons.mic_none_rounded,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

/// Yazı alanını daraltmadan desteklenen ek ve yanıt seçeneklerini sunar.
class _AttachSheet extends StatelessWidget {
  const _AttachSheet({
    required this.history,
    required this.media,
    required this.camera,
    required this.files,
    required this.quickReplies,
    required this.telegram,
  });
  final bool history;
  final bool media;
  final bool camera;
  final bool files;
  final bool quickReplies;
  final bool telegram;

  @override
  Widget build(BuildContext context) {
    Widget option(String source, IconData icon, String label) => ListTile(
      leading: Icon(
        icon,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      title: Text(label),
      onTap: () => Navigator.of(context).pop(source),
    );
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          if (media)
            option('gallery', Icons.photo_library_outlined, tr('Galeri')),
          if (camera)
            option('camera', Icons.photo_camera_outlined, tr('Kamera')),
          if (files)
            option('file', Icons.insert_drive_file_outlined, tr('Dosya')),
          option('schedule', Icons.schedule_send_outlined, tr('Zamanla')),
          if (quickReplies)
            option('quick', Icons.bolt_outlined, tr('Hazır yanıtlar')),
          if (history)
            option(
              'history',
              Icons.history_rounded,
              tr('WhatsApp geçmişini içe aktar'),
            ),
          if (telegram)
            option('telegram', Icons.gif_box_outlined, tr('Çıkartma ve GIF')),
        ],
      ),
    );
  }
}

/// Seçilenlerin önizlemesi ve açıklama; Gönder açıklamayı (boş olabilir) döner.
class _SendPreviewSheet extends StatefulWidget {
  final String packageName;
  const _SendPreviewSheet({
    required this.packageName,
    required this.items,
    required this.appName,
    required this.direct,
  });

  final List<OutgoingMedia> items;
  final String appName;

  /// Telegram'a doğrudan gider; değilse uygulama hazır açılır.
  final bool direct;

  @override
  State<_SendPreviewSheet> createState() => _SendPreviewSheetState();
}

class _SendPreviewSheetState extends State<_SendPreviewSheet> {
  final _caption = TextEditingController();

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 180,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: widget.items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final item = widget.items[i];
                return ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: SizedBox(
                    width: 150,
                    child: item.kind == 'photo'
                        ? Image.file(
                            File(item.path),
                            fit: BoxFit.cover,
                            cacheWidth: (150 * dpr).round(),
                          )
                        : ColoredBox(
                            color: scheme.surfaceContainerHigh,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  item.kind == 'video'
                                      ? Icons.movie_outlined
                                      : Icons.insert_drive_file_outlined,
                                  size: 40,
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Text(
                                    item.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 16),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _caption,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: tr('Açıklama ekle'),
                      helperText: widget.direct
                          ? null
                          : tr('{appName} hazır açılır; orada gönderin', {
                              'appName': widget.appName,
                            }),
                      filled: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                ComposerActions(
                  packageName: widget.packageName,
                  action: SendAction(
                    tooltip: tr('Gönder'),
                    onSend: () => Navigator.of(context).pop(_caption.text),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DayChip extends StatelessWidget {
  const _DayChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 12),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelMedium!.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

/// Karşı taraf yazıyor: üç zıplayan nokta ve metin.
class _TypingBubble extends StatefulWidget {
  const _TypingBubble({required this.text});

  final String text;

  @override
  State<_TypingBubble> createState() => _TypingBubbleState();
}

class _TypingBubbleState extends State<_TypingBubble>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(top: 6, bottom: 2),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppTheme.incomingBubble(brightness),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              AnimatedBuilder(
                animation: _controller,
                builder: (_, _) {
                  final t = (_controller.value * 3 - i).clamp(0.0, 1.0);
                  final lift = t < 0.5 ? t * 2 : (1 - t) * 2;
                  return Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    transform: Matrix4.translationValues(0, -4 * lift, 0),
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: AppTheme.online.withValues(alpha: 0.5 + lift / 2),
                      shape: BoxShape.circle,
                    ),
                  );
                },
              ),
            const SizedBox(width: 8),
            Text(
              widget.text,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppTheme.online,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    super.key,
    required this.message,
    required this.bridge,
    required this.showSender,
    required this.groupStart,
    required this.groupEnd,
    required this.appName,
    required this.onOpenMedia,
    required this.onLongPress,
    this.sourcePackage,
  });

  final VoidCallback onLongPress;

  /// Kişi ekranında mesajın geldiği (ya da gittiği) uygulama.
  final String? sourcePackage;
  final Message message;
  final CoreBridge bridge;
  final bool showSender;
  final bool groupStart;
  final bool groupEnd;
  final String appName;

  /// Giden mesajda ✓ / ✓✓ (yalnızca Telegram okundu bilgisi verir).
  final VoidCallback onOpenMedia;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final brightness = theme.brightness;
    final mine = message.outgoing;
    final textColor = mine ? Colors.white : scheme.onSurface;
    final radius = BorderRadius.circular(19);
    final fill = mine
        ? AppTheme.outgoing(brightness)
        : AppTheme.incomingBubble(brightness);
    final sticker = message.mediaKind == 'sticker' && message.mediaPath != null;
    final voice = message.isVoice && message.downloadable;
    final showText =
        !(message.mediaPath != null && message.textIsMediaLabel) &&
        !(voice && message.textIsVoiceLabel);
    final meta = Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (message.deleted) ...[
          Icon(
            Icons.delete_forever_outlined,
            size: 13,
            color: mine
                ? textColor.withValues(alpha: 0.8)
                : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 2),
          Text(
            'silindi · ',
            style: theme.textTheme.labelSmall?.copyWith(
              color: mine ? textColor.withValues(alpha: 0.8) : scheme.error,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
        if (sourcePackage case final source?) ...[
          AppIcon(
            packageName: source,
            size: 15,
            color: mine && !sticker ? Colors.white : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 4),
        ],
        if (message.starred) ...[
          Icon(
            Icons.bookmark_border_rounded,
            size: 13,
            color: mine
                ? textColor.withValues(alpha: 0.85)
                : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 3),
        ],
        Text(
          message.auto
              ? '${formatClock(message.time)} · otomatik'
              : formatClock(message.time),
          style: theme.textTheme.labelSmall?.copyWith(
            color: mine && !sticker
                ? Colors.white.withValues(alpha: .9)
                : scheme.onSurfaceVariant,
          ),
        ),
        if (mine) ...[
          const SizedBox(width: 3),
          MessageStatus(
            foreground: sticker ? scheme.onSurfaceVariant : textColor,
            state: message.sendState,
            delivered: message.delivered,
            read: message.read,
            handoff: message.handoff,
          ),
          if (message.failed) ...[
            const SizedBox(width: 2),
            Text(
              tr('Gönderilemedi'),
              style: theme.textTheme.labelSmall?.copyWith(
                color: sticker ? scheme.error : Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ],
    );

    final inline =
        showText &&
        message.mediaPath == null &&
        !message.openableWithoutPreview &&
        !message.mediaOnlyInSourceApp &&
        !voice &&
        !message.pending &&
        !message.failed &&
        !message.deleted;
    final text = Text(
      localizeStored(message.text),
      textDirection: textDirectionOf(message.text),
      style: theme.textTheme.bodyLarge?.copyWith(
        color: textColor,
        height: 1.28,
      ),
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showSender && message.sender != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(
              message.sender!,
              style: theme.textTheme.labelLarge?.copyWith(
                color: AppTheme.senderColor(message.sender!, brightness),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        if (message.mediaPath != null)
          _MediaPreview(message: message, onTap: onOpenMedia)
        else if (voice)
          _VoiceBubble(message: message, bridge: bridge, color: textColor)
        else if (message.openableWithoutPreview)
          _OpenableMedia(
            message: message,
            color: textColor,
            onTap: onOpenMedia,
          ),
        if (message.mediaOnlyInSourceApp)
          _SourceOnlyMedia(
            message: message,
            appName: appName,
            color: textColor,
            onTap: onOpenMedia,
          )
        else if (inline)
          Wrap(
            textDirection: TextDirection.ltr,
            crossAxisAlignment: WrapCrossAlignment.end,
            alignment: WrapAlignment.end,
            spacing: 9,
            children: [text, meta],
          )
        else if (showText && !message.openableWithoutPreview)
          Padding(
            padding: EdgeInsets.only(top: message.mediaPath != null ? 6 : 0),
            child: text,
          ),
        // Telegram'a gönderilen fotoğraf/video/ses yüklenirken yüzdesi.
        if (mine && message.pending)
          _UploadStatus(
            bridge: bridge,
            messageId: message.id,
            color: textColor.withValues(alpha: 0.85),
          ),
        if (!inline) Align(alignment: Alignment.centerRight, child: meta),
      ],
    );
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * .80,
        ),
        child: GestureDetector(
          onTap: message.failed ? onLongPress : null,
          onLongPress: onLongPress,
          child: Padding(
            padding: EdgeInsets.only(
              top: groupStart ? 7 : 2,
              bottom: groupEnd ? 1 : 0,
            ),
            child: Container(
              decoration: sticker
                  ? null
                  : BoxDecoration(color: fill, borderRadius: radius),
              padding: sticker
                  ? EdgeInsets.zero
                  : const EdgeInsets.fromLTRB(14, 9, 12, 8),
              child: inline ? content : IntrinsicWidth(child: content),
            ),
          ),
        ),
      ),
    );
  }
}

enum _ChatAction { media, open, receipts, merge, contact }

class _GroupSenderAvatar extends StatelessWidget {
  const _GroupSenderAvatar({required this.message});
  final Message message;

  @override
  Widget build(BuildContext context) {
    final fallback = InitialsAvatar(title: message.sender ?? '', size: 32);
    final path = message.senderAvatarPath;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: 32,
        child: path == null || message.deleted
            ? fallback
            : ClipOval(
                child: Image.file(
                  File(path),
                  fit: BoxFit.cover,
                  cacheWidth: 96,
                  errorBuilder: (_, _, _) => fallback,
                ),
              ),
      ),
    );
  }
}

class _ChatPaper extends CustomPainter {
  const _ChatPaper(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const icons = [
      Icons.chat_bubble_outline_rounded,
      Icons.star_border_rounded,
      Icons.headphones_rounded,
      Icons.sentiment_satisfied_alt_outlined,
      Icons.alternate_email_rounded,
      Icons.camera_alt_outlined,
      Icons.favorite_border_rounded,
      Icons.send_outlined,
      Icons.music_note_outlined,
    ];
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (final (i, icon) in icons.indexed) {
      final painter = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontFamily: icon.fontFamily,
            fontSize: i.isEven ? 24 : 19,
            color: color,
          ),
        ),
      )..layout();
      for (double y = 22 + (i ~/ 3) * 62.0; y < size.height + 16; y += 186) {
        for (
          double x = 20 + i % 3 * 70.0 + (i ~/ 3) * 23;
          x < size.width + 16;
          x += 210
        ) {
          canvas.save();
          canvas.translate(x, y);
          canvas.rotate(i.isEven ? -.27 : .28);
          painter.paint(
            canvas,
            Offset(-painter.width / 2, -painter.height / 2),
          );
          canvas.restore();
        }
      }
      painter.dispose();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ChatPaper old) => color != old.color;
}

/// Sohbetin üstünde bir kez: burada okumak "görüldü" göndermez.
class _GhostHint extends StatelessWidget {
  const _GhostHint({required this.appName, required this.onDismiss});

  final String appName;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        child: Row(
          children: [
            Icon(Icons.visibility_off_outlined, color: scheme.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                tr(
                  'Burada okumak {appName}\'ta "görüldü" göndermez. Yanıt verirseniz gider.',
                  {'appName': appName},
                ),
                style: TextStyle(color: scheme.onSecondaryContainer),
              ),
            ),
            TextButton(onPressed: onDismiss, child: Text(tr('Anladım'))),
          ],
        ),
      ),
    );
  }
}

extension on Message {
  /// Sesli mesajın metni yalnızca "🎤 Sesli mesaj" etiketi mi.
  bool get textIsVoiceLabel =>
      text == '🎤 Sesli mesaj' || text == '🎵 Ses dosyası';
}

/// Fotoğraf/çıkartma/video önizlemesi; videolarda oynat simgesi.
class _MediaPreview extends StatelessWidget {
  const _MediaPreview({required this.message, required this.onTap});

  final Message message;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final sticker = message.mediaKind == 'sticker';
    final maxWidth = sticker ? 160.0 : 260.0;
    return GestureDetector(
      onTap: sticker ? null : onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(sticker ? 0 : 14),
        child: Stack(
          alignment: Alignment.center,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: maxWidth,
                maxHeight: sticker ? 160 : 320,
              ),
              child: Image.file(
                File(message.mediaPath!),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                // Ekrandaki boyutta çözülür: tam çözünürlüklü fotoğraf
                // kaydırırken takılmaya yol açıyordu.
                cacheWidth: (maxWidth * MediaQuery.devicePixelRatioOf(context))
                    .round(),
                // Dosya silinmiş ya da çözülemiyorsa yalnızca metin kalır.
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
            if (formatMediaInfo(
                  seconds: message.mediaDuration,
                  bytes: message.mediaSize,
                )
                case final info? when message.isVideo)
              Positioned(
                left: 8,
                bottom: 8,
                child: _MediaInfoBadge(text: info),
              ),
            if (message.isVideo)
              Container(
                decoration: const BoxDecoration(
                  color: Colors.black45,
                  shape: BoxShape.circle,
                ),
                padding: const EdgeInsets.all(8),
                child: Icon(
                  message.mediaKind == 'animation'
                      ? Icons.gif_rounded
                      : Icons.play_arrow_outlined,
                  color: Colors.white,
                  size: 36,
                  semanticLabel: tr('Oynat'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Önizlemesi olmayan ama indirilip açılabilen medya (Telegram videosu, dosya).
class _OpenableMedia extends StatelessWidget {
  const _OpenableMedia({
    required this.message,
    required this.color,
    required this.onTap,
  });

  final Message message;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              message.isVideo
                  ? Icons.play_circle_outline_rounded
                  : Icons.image_outlined,
              color: color,
              size: 36,
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    localizeStored(message.text),
                    style: TextStyle(color: color, fontWeight: FontWeight.w600),
                  ),
                  if (formatMediaInfo(
                        seconds: message.mediaDuration,
                        bytes: message.mediaSize,
                      )
                      case final info?)
                    Text(
                      info,
                      style: TextStyle(
                        color: color.withValues(alpha: 0.75),
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Telegram sesli mesajı: indirilir ve uygulamada çalınır.
class _VoiceBubble extends StatefulWidget {
  const _VoiceBubble({
    required this.message,
    required this.bridge,
    required this.color,
  });

  final Message message;
  final CoreBridge bridge;
  final Color color;

  @override
  State<_VoiceBubble> createState() => _VoiceBubbleState();
}

class _VoiceBubbleState extends State<_VoiceBubble> {
  VideoPlayerController? _player;
  bool _loading = false;

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    var player = _player;
    if (player == null) {
      setState(() => _loading = true);
      final file = await widget.bridge.downloadMedia(widget.message.id);
      if (!mounted) return;
      if (file == null) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Sesli mesaj indirilemedi.'))),
        );
        return;
      }
      player = VideoPlayerController.file(File(file.path));
      await player.initialize();
      player.addListener(() {
        if (mounted) setState(() {});
      });
      if (!mounted) {
        await player.dispose();
        return;
      }
      setState(() {
        _player = player;
        _loading = false;
      });
    }
    final value = player.value;
    if (value.isPlaying) {
      await player.pause();
    } else {
      if (value.position >= value.duration) await player.seekTo(Duration.zero);
      await player.play();
    }
  }

  static String _clock(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final value = _player?.value;
    final total = value?.duration ?? Duration.zero;
    final position = value?.position ?? Duration.zero;
    final progress = total.inMilliseconds == 0
        ? 0.0
        : (position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    return SizedBox(
      width: 220,
      child: Row(
        children: [
          SizedBox(
            width: 40,
            height: 40,
            child: _loading
                ? Padding(
                    padding: const EdgeInsets.all(10),
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: widget.color,
                    ),
                  )
                : IconButton(
                    padding: EdgeInsets.zero,
                    onPressed: _toggle,
                    icon: Icon(
                      value?.isPlaying ?? false
                          ? Icons.pause_circle_outline_rounded
                          : Icons.play_circle_outline_rounded,
                      color: widget.color,
                      size: 38,
                    ),
                    tooltip: value?.isPlaying ?? false
                        ? tr('Duraklat')
                        : tr('Dinle'),
                  ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 4,
                    color: widget.color,
                    backgroundColor: widget.color.withValues(alpha: 0.25),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  total == Duration.zero
                      ? tr('Sesli mesaj')
                      : '${_clock(position)} / ${_clock(total)}',
                  style: TextStyle(
                    color: widget.color.withValues(alpha: 0.8),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Bildirimle görseli gelmeyen medya (ör. WhatsApp videosu): kaynakta aç.
class _SourceOnlyMedia extends StatelessWidget {
  const _SourceOnlyMedia({
    required this.message,
    required this.appName,
    required this.color,
    required this.onTap,
  });

  final Message message;
  final String appName;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              message.isVideo
                  ? Icons.play_circle_outline_rounded
                  : message.isVoice
                  ? Icons.mic_none_rounded
                  : Icons.image_outlined,
              color: color,
              size: 34,
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Simge zaten türü gösteriyor; "🎥 Video" etiketindeki emoji tekrar olur.
                  Text(
                    localizeStored(message.text).replaceFirst(
                      RegExp(r'^[^\p{L}\p{N}]+', unicode: true),
                      '',
                    ),
                    style: TextStyle(color: color, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    tr('{appName}\'ta aç', {'appName': appName}),
                    style: TextStyle(
                      color: color.withValues(alpha: 0.75),
                      fontSize: 12,
                      decoration: TextDecoration.underline,
                      decorationColor: color.withValues(alpha: 0.75),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Video önizlemesinin köşesinde süre ve boyut ("1:23 · 4,2 MB").
class _MediaInfoBadge extends StatelessWidget {
  const _MediaInfoBadge({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.black54,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Text(
        text,
        style: const TextStyle(color: Colors.white, fontSize: 12),
      ),
    ),
  );
}

/// Gönderilmekte olan mesajın dosyası yükleniyorsa "Yükleniyor %42". Yazı
/// mesajında (yüklenecek dosya yok) hiçbir şey göstermez.
class _UploadStatus extends StatefulWidget {
  const _UploadStatus({
    required this.bridge,
    required this.messageId,
    required this.color,
  });

  final CoreBridge bridge;
  final String messageId;
  final Color color;

  @override
  State<_UploadStatus> createState() => _UploadStatusState();
}

class _UploadStatusState extends State<_UploadStatus> {
  double? _progress;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _check();
    _poll = Timer.periodic(const Duration(milliseconds: 400), (_) => _check());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    try {
      final progress = await widget.bridge.uploadProgress(widget.messageId);
      if (mounted && progress != _progress) {
        setState(() => _progress = progress);
      }
    } catch (_) {
      // Eski yerel taraf ya da test: yüzde gösterilmez.
      _poll?.cancel();
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    if (progress == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              value: progress,
              color: widget.color,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            tr('Yükleniyor %{percent}', {'percent': (progress * 100).round()}),
            style: Theme.of(
              context,
            ).textTheme.labelSmall?.copyWith(color: widget.color),
          ),
        ],
      ),
    );
  }
}

/// Sesli mesajın altında: yazıya çevrilmiş hali ya da "Yazıya çevir".
class VoiceTranscript extends StatelessWidget {
  const VoiceTranscript({
    super.key,
    required this.text,
    required this.busy,
    required this.mine,
    required this.onTranscribe,
  });

  final String? text;
  final bool busy;
  final bool mine;
  final VoidCallback onTranscribe;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final transcript = text;
    final Widget child;
    if (transcript != null) {
      child = Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.subtitles_outlined,
                  size: 14,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Text(
                  tr('Yazıya çevrildi'),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            SelectableText(transcript, style: theme.textTheme.bodyMedium),
          ],
        ),
      );
    } else {
      child = Material(
        color: scheme.surfaceContainerHigh,
        shape: StadiumBorder(side: BorderSide(color: scheme.outlineVariant)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: busy ? null : onTranscribe,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (busy)
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: scheme.primary,
                    ),
                  )
                else
                  Icon(
                    Icons.subtitles_outlined,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                const SizedBox(width: 6),
                Text(
                  busy ? tr('Yazıya çevriliyor…') : tr('Yazıya çevir'),
                  style: theme.textTheme.labelMedium,
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(
        top: 4,
        bottom: 4,
        left: mine ? 48 : 4,
        right: mine ? 4 : 48,
      ),
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: child,
      ),
    );
  }
}

/// Balonun altındaki tek dokunuşluk işler: kodu kopyala, ara, takvime ekle…
class SmartChips extends StatelessWidget {
  const SmartChips({
    super.key,
    required this.actions,
    required this.mine,
    required this.onTap,
  });

  final List<SmartAction> actions;
  final bool mine;

  /// [remind]: tarih için "Hatırlat" (yoksa "Takvime ekle").
  final void Function(SmartAction action, bool remind) onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget chip(IconData icon, String label, VoidCallback onPressed) =>
        Material(
          color: scheme.surfaceContainerHigh,
          shape: StadiumBorder(side: BorderSide(color: scheme.outlineVariant)),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 16, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Text(label, style: theme.textTheme.labelMedium),
                ],
              ),
            ),
          ),
        );
    final chips = <Widget>[
      for (final a in actions)
        ...switch (a.kind) {
          SmartKind.code => [
            chip(
              Icons.password_rounded,
              tr('Kodu kopyala'),
              () => onTap(a, false),
            ),
          ],
          SmartKind.phone => [
            chip(
              Icons.call_outlined,
              tr('Telefonla ara'),
              () => onTap(a, false),
            ),
          ],
          SmartKind.iban => [
            chip(
              Icons.account_balance_outlined,
              tr('IBAN\'ı kopyala'),
              () => onTap(a, false),
            ),
          ],
          SmartKind.email => [
            chip(
              Icons.alternate_email_rounded,
              tr('E-postayı kopyala'),
              () => onTap(a, false),
            ),
          ],
          SmartKind.link => [
            chip(
              Icons.link_rounded,
              tr('Bağlantıyı aç'),
              () => onTap(a, false),
            ),
          ],
          SmartKind.map || SmartKind.address => [
            chip(
              Icons.place_outlined,
              tr('Haritada aç'),
              () => onTap(a, false),
            ),
          ],
          SmartKind.when => [
            chip(
              Icons.event_outlined,
              tr('Takvime ekle'),
              () => onTap(a, false),
            ),
            chip(Icons.alarm_rounded, tr('Hatırlat'), () => onTap(a, true)),
          ],
        },
    ];
    return Padding(
      padding: EdgeInsets.only(
        top: 4,
        bottom: 4,
        left: mine ? 48 : 4,
        right: mine ? 4 : 48,
      ),
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          alignment: mine ? WrapAlignment.end : WrapAlignment.start,
          children: chips,
        ),
      ),
    );
  }
}

class _KeepNudge extends StatelessWidget {
  const _KeepNudge({
    required this.appName,
    required this.onEnable,
    required this.onDismiss,
  });

  final String appName;
  final VoidCallback onEnable;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        child: Row(
          children: [
            Icon(Icons.bolt_outlined, color: scheme.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                tr(
                  'Şu an gönderince {appName} açılıyor. Açarsanız bu sohbetten mesaj geldiğinde yanıtlarınız doğrudan gider.',
                  {'appName': appName},
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSecondaryContainer,
                ),
              ),
            ),
            TextButton(onPressed: onEnable, child: Text(tr('Aç'))),
            IconButton(
              tooltip: tr('Kapat'),
              onPressed: onDismiss,
              icon: const Icon(Icons.close_rounded, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReactionChoices extends StatelessWidget {
  const _ReactionChoices({required this.telegram, required this.selected});
  final bool telegram;
  final String? selected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 6),
              Icon(
                telegram ? Icons.send_outlined : Icons.lock_outline,
                size: 16,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  telegram
                      ? tr('Telegram’da tepki ver')
                      : tr('Yalnızca OneChat’te'),
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              if (selected != null)
                TextButton(
                  onPressed: () => Navigator.pop(context, 'react:$selected'),
                  child: Text('$selected  ${tr('Kaldır')}'),
                ),
            ],
          ),
          if (!telegram || selected == null) ...[
            const SizedBox(height: 6),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                for (final emoji in const ['👍', '❤️', '😂', '😮', '😢', '🙏'])
                  IconButton(
                    style: IconButton.styleFrom(
                      backgroundColor: selected == emoji
                          ? colors.secondaryContainer
                          : null,
                    ),
                    onPressed: () => Navigator.pop(context, 'react:$emoji'),
                    icon: Text(emoji, style: const TextStyle(fontSize: 24)),
                  ),
                IconButton(
                  tooltip: tr('Emoji'),
                  icon: const Icon(Icons.add_circle_outline_rounded),
                  onPressed: () => Navigator.pop(context, 'moreEmoji'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ReactionBar extends StatelessWidget {
  const _ReactionBar({required this.mine, required this.reactions});
  final bool mine;
  final List<ChatReaction> reactions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final counts = <String, int>{};
    for (final r in reactions) {
      counts[r.emoji] = (counts[r.emoji] ?? 0) + 1;
    }
    final label = reactions.map((r) => '${r.actor} ${r.emoji}').join(', ');
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Semantics(
          label: label,
          button: true,
          child: Material(
            color: theme.colorScheme.surfaceContainerHigh,
            shape: StadiumBorder(
              side: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: () => showModalBottomSheet<void>(
                context: context,
                showDragHandle: true,
                useSafeArea: true,
                builder: (context) => SafeArea(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: reactions.length,
                    itemBuilder: (_, i) {
                      final r = reactions[i];
                      return ListTile(
                        leading: Text(
                          r.emoji,
                          style: theme.textTheme.titleLarge,
                        ),
                        title: Text(r.actor),
                        subtitle: Text(r.notice.text),
                      );
                    },
                  ),
                ),
              ),
              child: ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  child: Wrap(
                    spacing: 6,
                    children: [
                      for (final entry in counts.entries.take(4))
                        Text(
                          entry.value == 1
                              ? entry.key
                              : '${entry.key} ${entry.value}',
                          style: theme.textTheme.titleSmall,
                        ),
                      if (counts.length > 4) Text('+${counts.length - 4}'),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
