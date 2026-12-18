import '../core/device_inbox.dart';
import 'merge_chats_screen.dart';
import '../core/reload_queue.dart';
import 'phone_screen.dart';
import 'package:mesaj_merkezi/l10n/l10n.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_scope.dart';
import '../core/apps.dart';
import '../core/bridge.dart';
import '../core/focus.dart';
import '../core/models.dart';
import '../core/open_conversation.dart';
import '../core/people.dart';
import '../core/settings.dart';
import '../core/telegram.dart';
import '../core/web_services.dart';
import '../ui/avatars.dart';
import '../ui/theme.dart';
import 'archive_screen.dart';
import 'chat_screen.dart';
import 'conversation_widgets.dart';
import 'engagement.dart';
import 'rules_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'services_screen.dart';
import 'setup_checklist.dart';
import 'tips.dart';
import 'starred_screen.dart';
import 'summary_screen.dart';
import 'welcome_screen.dart';

/// Tüm uygulamalardan gelen sohbetlerin tek listesi.
class InboxScreen extends StatefulWidget {
  const InboxScreen({
    super.key,
    required this.bridge,
    this.web,
    this.webUnread = 0,
  });

  final CoreBridge bridge;

  /// Verilirse filtre çiplerinin sonunda "+ Ekle" çipi servis ekler.
  final WebBridge? web;
  final int webUnread;

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

/// Servis bu kadar süre bağlanmazsa uyarı gösterilir. Uygulama açılırken
/// sistemin servisi bağlaması bir an sürer; uyarı boşuna yanıp sönmesin.
const serviceWarningDelay = Duration(seconds: 3);

class _InboxScreenState extends State<InboxScreen> with WidgetsBindingObserver {
  ListenerStatus? _status;
  bool _showServiceWarning = false;
  Timer? _warningTimer;
  DeviceInbox _device = DeviceInbox();
  Map<String, Conversation> _apps = {};
  List<Conversation> _conversations = const [];
  List<WaitingPerson> _waiting = const [];
  List<SnoozedConversation> _snoozed = const [];

  /// Odak modu açıkken listenin üstünde şerit.
  FocusStatus? _focus;
  List<PersonSuggestion> _suggestions = const [];

  /// Kurulum listesi için; okunamazsa (eski yerel taraf) eski öneri kartı.
  SystemHealth? _health;
  TelegramStatus? _telegram;
  int _archivedCount = 0;
  bool _unifiedEnabled = true;
  Set<String> _keepSource = const {};

  /// Seçili uygulama filtresi (görünen ad); null = tümü.
  String? _appFilter;
  _ChatType _type = _ChatType.all;
  final _reload = ReloadQueue();
  bool _ready = false;
  bool _fullRead = true;
  bool get _unfiltered => _appFilter == null && _type == _ChatType.all;
  StreamSubscription<String>? _changes;
  StreamSubscription<bool>? _statusChanges;
  StreamSubscription<String>? _openRequests;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _changes = widget.bridge.changes.listen((key) {
      if (key == deviceChanged) _fullRead = true;
      _reload.run(_readInbox);
    });
    _statusChanges = widget.bridge.listenerStatusChanges.listen((connected) {
      final status = _status;
      if (status != null) _applyStatus(status.withConnected(connected));
    });
    _openRequests = widget.bridge.openRequests.listen(_openByKey);
    _refresh().then((_) async {
      // Uygulama bir birleşik bildirime dokunularak açıldıysa o sohbete git.
      final key = await widget.bridge.takeLaunchConversation();
      if (key != null) await _openByKey(key);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _changes?.cancel();
    _statusChanges?.cancel();
    _openRequests?.cancel();
    _warningTimer?.cancel();
    super.dispose();
  }

  // Kullanıcı ayarlardan izni verip geri döndüğünde ekranı güncelle.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final status = await widget.bridge.listenerStatus();
    if (!mounted) return;
    _applyStatus(status);
    await _load();
  }

  void _applyStatus(ListenerStatus status) {
    final broken = status.enabled && !status.connected;
    setState(() {
      _status = status;
      if (!broken) _showServiceWarning = false;
    });
    if (!broken) {
      _warningTimer?.cancel();
      _warningTimer = null;
    } else if (!_showServiceWarning && _warningTimer == null) {
      _warningTimer = Timer(serviceWarningDelay, () {
        _warningTimer = null;
        final current = _status;
        if (mounted &&
            current != null &&
            current.enabled &&
            !current.connected) {
          setState(() => _showServiceWarning = true);
        }
      });
    }
  }

  Future<void> _rebind() async {
    await widget.bridge.rebindListener();
    // Bağlanırsa durum olayı uyarıyı kaldırır; bu yalnızca yedek kontrol.
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) await _refresh();
  }

  Future<void> _load() {
    _fullRead = true;
    return _reload.run(_readInbox);
  }

  Future<void> _readInbox() async {
    if (!mounted) return;
    final full = _fullRead || !_ready;
    _fullRead = false;
    final apps = await widget.bridge.conversations();
    final device = full ? await DeviceInbox.load(widget.bridge, apps) : _device;
    final conversations = device.project(apps);
    final archivedCount = await widget.bridge.archivedCount();
    final settings = full ? await widget.bridge.settings() : null;
    var waiting = _waiting;
    var snoozed = _snoozed;
    var suggestions = _suggestions;
    try {
      waiting = await widget.bridge.waiting();
      snoozed = await widget.bridge.snoozed();
    } catch (_) {
      // Eski yerel taraf ya da test.
    }
    try {
      suggestions = await widget.bridge.personSuggestions();
    } catch (_) {
      // Eski yerel taraf ya da test.
    }
    var health = _health;
    var telegram = _telegram;
    if (full) {
      try {
        health = await widget.bridge.health();
        telegram = await widget.bridge.telegramStatus();
      } catch (_) {
        // Eski yerel taraf ya da test: kurulum listesi gösterilmez.
      }
    }
    var focus = _focus;
    try {
      focus = await widget.bridge.focusStatus();
    } catch (_) {
      // Eski yerel taraf ya da test: odak şeridi gösterilmez.
    }
    if (!mounted) return;
    setState(() {
      _ready = true;
      _focus = focus;
      _device = device;
      _apps = {for (final c in apps) c.key: c};
      _conversations = conversations;
      if (_appFilter != null &&
          !conversations.any(
            (c) => MessagingApp.of(c.packageName).name == _appFilter,
          )) {
        _appFilter = null;
      }
      _archivedCount = archivedCount;
      if (settings != null) {
        _unifiedEnabled = settings.unifiedNotifications;
        _keepSource = settings.keepSourcePackages;
      }
      _waiting = device.waiting(waiting, conversations);
      _snoozed = snoozed;
      _suggestions = suggestions;
      _health = health;
      _telegram = telegram;
    });
  }

  Future<void> _waitingActions(WaitingPerson p) async {
    final bottom = AppScope.maybeOf(context)?.prefs.waitingBottom ?? false;
    final choice = await showWaitingPanel<String>(
      context,
      bottom: bottom,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.done_rounded),
              title: Text(tr('Yanıt gerekmez')),
              subtitle: Text(tr('Yeni mesaj gelene kadar listeden kalkar')),
              onTap: () => Navigator.of(context).pop('dismiss'),
            ),
            ListTile(
              leading: const Icon(Icons.alarm_rounded),
              title: Text(tr('Sonra hatırlat')),
              onTap: () => Navigator.of(context).pop('snooze'),
            ),
          ],
        ),
      ),
    );
    if (choice == 'dismiss') {
      await widget.bridge.dismissWaiting(p.key);
    } else if (choice == 'snooze' && mounted) {
      final at = await pickLaterTime(
        context,
        title: tr('Ne zaman hatırlatılsın?'),
        anchorBottom: bottom,
      );
      if (at == null) return;
      await widget.bridge.snooze(p.key, at);
    }
    await _load();
  }

  Widget _waitingStrip() => WaitingStrip(
    people: _waiting,
    onOpen: (p) => _openByKey(p.key),
    onLongPress: _waitingActions,
    onManage: _manageWaiting,
  );

  Future<void> _manageWaiting() async {
    final people = List<WaitingPerson>.of(_waiting);
    final selected = <String>{};
    final bottom = AppScope.maybeOf(context)?.prefs.waitingBottom ?? false;
    final action = await showWaitingPanel<(String, Set<String>)>(
      context,
      bottom: bottom,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .72,
            child: Column(
              children: [
                ListTile(
                  title: Text(tr('Bekleyenleri yönet')),
                  trailing: TextButton(
                    onPressed: () => update(() {
                      if (selected.length == people.length) {
                        selected.clear();
                      } else {
                        selected.addAll(people.map((p) => p.key));
                      }
                    }),
                    child: Text(tr('Tümünü seç')),
                  ),
                ),
                if (!bottom)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: selected.isEmpty
                                ? null
                                : () => Navigator.pop(context, (
                                    'dismiss',
                                    Set<String>.of(selected),
                                  )),
                            child: Text(
                              tr('Seçilenleri kaldır'),
                              textAlign: TextAlign.center,
                              maxLines: 2,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: selected.isEmpty
                                ? null
                                : () => Navigator.pop(context, (
                                    'snooze',
                                    Set<String>.of(selected),
                                  )),
                            child: Text(
                              tr('Sonra hatırlat'),
                              textAlign: TextAlign.center,
                              maxLines: 2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: ListView.builder(
                    itemCount: people.length,
                    itemBuilder: (context, index) {
                      final person = people[index];
                      return CheckboxListTile(
                        value: selected.contains(person.key),
                        title: Text(person.title),
                        secondary: ConversationAvatar(
                          title: person.title,
                          packageName: person.packageName,
                          avatarPath: person.avatarPath,
                          size: 38,
                        ),
                        onChanged: (value) => update(() {
                          if (value == true) {
                            selected.add(person.key);
                          } else {
                            selected.remove(person.key);
                          }
                        }),
                      );
                    },
                  ),
                ),
                if (bottom)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: selected.isEmpty
                                ? null
                                : () => Navigator.pop(context, (
                                    'dismiss',
                                    Set<String>.of(selected),
                                  )),
                            child: Text(
                              tr('Seçilenleri kaldır'),
                              textAlign: TextAlign.center,
                              maxLines: 2,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: selected.isEmpty
                                ? null
                                : () => Navigator.pop(context, (
                                    'snooze',
                                    Set<String>.of(selected),
                                  )),
                            child: Text(
                              tr('Sonra hatırlat'),
                              textAlign: TextAlign.center,
                              maxLines: 2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (action == null || !mounted) return;
    DateTime? at;
    if (action.$1 == 'snooze') {
      at = await pickLaterTime(
        context,
        title: tr('Ne zaman hatırlatılsın?'),
        anchorBottom: bottom,
      );
      if (at == null || !mounted) return;
    }
    var failed = false;
    for (final key in action.$2) {
      try {
        if (at == null) {
          await widget.bridge.dismissWaiting(key);
        } else {
          await widget.bridge.snooze(key, at);
        }
      } catch (_) {
        failed = true;
      }
    }
    await _load();
    if (failed && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Bazı işlemler tamamlanamadı.'))),
      );
    }
  }

  Future<void> _openByKey(String key) async {
    final loaded = await loadConversation(widget.bridge, key);
    if (loaded == null || !mounted) return;

    if (loaded.members.isNotEmpty) {
      await _push(
        ChatScreen(
          bridge: widget.bridge,
          conversation: preferredMember(loaded.members),
          members: loaded.members,
        ),
      );
    } else {
      await _open(loaded.conversation);
    }
  }

  Future<void> _enableUnified() async {
    final settings = await widget.bridge.settings();
    await widget.bridge.requestNotificationPermission();
    await widget.bridge.updateSettings(
      settings.copyWith(unifiedNotifications: true),
    );
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Birleşik bildirimler açık. Yeni mesajlar artık OneChat bildirimiyle gelecek.',
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    if (status == null || !_ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    // Kaydedilmiş geçmişi okumak bildirim erişimi gerektirmez.
    if (!status.enabled && _conversations.isEmpty && _archivedCount == 0) {
      return Scaffold(
        appBar: AppBar(actions: [_menu()]),
        body: WelcomeScreen(
          onGrant: widget.bridge.openListenerSettings,
          restrictedSettings: status.restrictedSettings,
          onAppInfo: widget.bridge.openAppSettings,
        ),
      );
    }
    final unreadTotal = _conversations.fold<int>(0, (n, c) => n + c.unread);
    final scope = AppScope.maybeOf(context);
    final bottom = scope?.prefs.bottomBar ?? false;
    final waitingBottom = scope?.prefs.waitingBottom ?? false;
    final showPromo =
        !_unifiedEnabled && !(scope?.prefs.unifiedPromoDismissed ?? false);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            if (!bottom) _toolbar(unreadTotal),
            if (!status.enabled)
              TextButton.icon(
                onPressed: widget.bridge.openListenerSettings,
                icon: const Icon(Icons.notifications_off_outlined),
                label: Text(tr('Bildirim erişimini aç')),
              ),
            if (_showServiceWarning)
              ServiceWarning(
                xiaomi: status.xiaomi,
                onOpenAutostart: widget.bridge.openAutostartSettings,
                onOpenAppSettings: widget.bridge.openAppSettings,
                onRebind: _rebind,
              ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _refresh,
                child: _buildInbox(context, showPromo, scope),
              ),
            ),
            if (waitingBottom && _unfiltered && _waiting.isNotEmpty)
              _waitingStrip(),
            if (bottom) _toolbar(unreadTotal),
          ],
        ),
      ),
    );
  }

  Widget _buildInbox(BuildContext context, bool showPromo, AppScope? scope) {
    // Kurulum listesi okunabiliyorsa birleşik bildirim önerisi onun bir adımı.
    final health = _health;
    final checklist = health == null || scope == null
        ? null
        : SetupChecklist(
            bridge: widget.bridge,
            prefs: scope.prefs,
            health: health,
            settings: AppSettings(
              unifiedNotifications: _unifiedEnabled,
              keepSourcePackages: _keepSource,
            ),
            usesWhatsApp: _conversations.any(
              (c) => c.packageName.startsWith('com.whatsapp'),
            ),
            telegram: _telegram,
            onChanged: _load,
          );
    final showChecklist =
        checklist != null && checklist.visible(DateTime.now());
    // Kurulum listesi açıkken ipucu beklesin: ekran kalabalıklaşmasın.
    final tip = showChecklist || scope == null
        ? null
        : tipForToday(scope.prefs, DateTime.now());
    final promo = showChecklist
        ? checklist
        : showPromo && checklist == null
        ? _UnifiedPromo(
            onEnable: _enableUnified,
            onDismiss: () async {
              await scope?.prefs.dismissUnifiedPromo();
              if (mounted) setState(() {});
            },
          )
        : null;
    if (_conversations.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [?promo, const _EmptyInbox()],
      );
    }

    // Filters choose people, never the reply destination.
    final visible = _type == _ChatType.all
        ? _conversations
        : _conversations
              .where((c) => c.isGroup == (_type == _ChatType.groups))
              .toList();
    final entries = groupByPerson(visible)
        .where(
          (entry) =>
              _appFilter == null ||
              entry.members.any(
                (m) => MessagingApp.of(m.packageName).name == _appFilter,
              ),
        )
        .toList();
    final byKey = {for (final c in _conversations) c.key: c};
    final suggestion = !_unfiltered
        ? null
        : _suggestions
              .where((s) => byKey.containsKey(s.a) && byKey.containsKey(s.b))
              .firstOrNull;

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (entries.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Center(child: Text(tr('Henüz mesaj yok'))),
            ),
          ),
        if (_focus case final focus? when focus.active)
          SliverToBoxAdapter(child: _focusBanner(focus)),
        if (_unfiltered && promo != null) SliverToBoxAdapter(child: promo),
        if (_unfiltered &&
            _waiting.isNotEmpty &&
            !(scope?.prefs.waitingBottom ?? false))
          SliverToBoxAdapter(child: _waitingStrip()),
        if (_unfiltered && tip != null && scope != null)
          SliverToBoxAdapter(
            child: TipCard(
              tip: tip,
              onDone: () async {
                await scope.prefs.advanceTip(DateTime.now());
                if (mounted) setState(() {});
              },
            ),
          ),
        if (suggestion != null)
          SliverToBoxAdapter(
            child: PersonSuggestionCard(
              a: byKey[suggestion.a]!,
              b: byKey[suggestion.b]!,
              reason: suggestion.reason,
              onMerge: () =>
                  _mergeSuggestion(byKey[suggestion.a]!, byKey[suggestion.b]!),
              onDismiss: () => _dismissSuggestion(suggestion),
            ),
          ),
        SliverList.builder(
          itemCount: entries.length,
          itemBuilder: (context, i) {
            final entry = entries[i];
            final summary = entry.summary;
            return ConversationTile(
              key: ValueKey(summary.key),
              conversation: summary,
              members: entry.isPerson ? entry.members : const [],
              onTap: () => _openEntry(entry),
              onLongPress: () => _entryActions(entry),
            );
          },
        ),
        if (_unfiltered && _snoozed.isNotEmpty)
          SliverToBoxAdapter(
            child: ListTile(
              leading: const Icon(Icons.alarm_rounded),
              title: Text(
                tr('{count} ertelenmiş sohbet', {'count': _snoozed.length}),
              ),
              subtitle: Text(tr('Zamanı gelince hatırlatılacak')),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () async {
                await showSnoozedSheet(context, widget.bridge, _snoozed);
                await _load();
              },
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }

  /// Özet ya da Kaydedilenler'den bir sohbete: o ekranı kapatmadan üstüne açılır.
  void _openFromScreen(String key) => _openByKey(key);

  Widget _focusBanner(FocusStatus focus) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Material(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          leading: Icon(
            Icons.bedtime_outlined,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          title: Text(tr('Odak modu açık')),
          subtitle: Text(
            focus.silenced > 0
                ? tr(
                    '{count, plural, one{# mesaj susturuldu} other{# mesaj susturuldu}}',
                    {'count': focus.silenced},
                  )
                : tr('Yalnızca VIP kişiler bildirim verir'),
          ),
          trailing: TextButton(
            onPressed: () async {
              await widget.bridge.setFocusManual(0);
              await _load();
            },
            child: Text(tr('Kapat')),
          ),
        ),
      ),
    );
  }

  Widget _toolbar(int unreadTotal) {
    // Yeni mesajların sayısı değişse de sekmeler yer değiştirmesin.
    int priority(String name) => switch (name.toLowerCase()) {
      'whatsapp' => 0,
      'olx.ro' || 'olx' => 1,
      'whatsapp business' => 2,
      _ => 3,
    };
    final names =
        _conversations
            .map((c) => MessagingApp.of(c.packageName).name)
            .toSet()
            .toList()
          ..sort((a, b) {
            final rank = priority(a).compareTo(priority(b));
            return rank != 0 ? rank : a.compareTo(b);
          });
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: [
        tr('Sohbetler'),
        if (unreadTotal > 0)
          tr('{unreadTotal} okunmamış', {'unreadTotal': unreadTotal}),
      ].join(', '),
      child: SizedBox(
        height: 34 + MediaQuery.textScalerOf(context).scale(22),
        child: Row(
          children: [
            IconButton(
              tooltip: tr('Tüm mesajlarda ara'),
              onPressed: () async {
                await showDialog<void>(
                  context: context,
                  builder: (_) => SearchScreen(bridge: widget.bridge),
                );
                if (mounted) await _load();
              },
              icon: const Icon(Icons.search_rounded),
            ),
            Expanded(
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  _filterTab(tr('Tümü'), null),
                  for (final name in names)
                    _filterTab(
                      name,
                      name,
                      package: _conversations
                          .firstWhere(
                            (c) => MessagingApp.of(c.packageName).name == name,
                          )
                          .packageName,
                    ),
                  if (widget.web case final web?)
                    IconButton(
                      icon: const Icon(Icons.add_rounded, size: 21),
                      color: theme.colorScheme.onSurfaceVariant,
                      tooltip: tr('Servis ekle'),
                      onPressed: () async {
                        await addWebService(context, web);
                        // Servisler ekranına uğramadan eklenen uygulamanın adını yenile.
                        await web.apps();
                        if (mounted) await _load();
                      },
                    ),
                ],
              ),
            ),
            PopupMenuButton<_ChatType>(
              tooltip: tr('Sohbet türü'),
              icon: Icon(switch (_type) {
                _ChatType.all => Icons.filter_list_rounded,
                _ChatType.groups => Icons.groups_outlined,
                _ChatType.direct => Icons.person_outline_rounded,
              }, color: theme.colorScheme.onSurfaceVariant),
              onSelected: (type) => setState(() => _type = type),
              itemBuilder: (_) => [
                for (final type in _ChatType.values)
                  CheckedPopupMenuItem(
                    value: type,
                    checked: type == _type,
                    child: Text(switch (type) {
                      _ChatType.all => tr('Tümü'),
                      _ChatType.groups => tr('Gruplar'),
                      _ChatType.direct => tr('Bire bir'),
                    }),
                  ),
              ],
            ),
            _menu(),
          ],
        ),
      ),
    );
  }

  Widget _filterTab(String label, String? value, {String? package}) {
    final theme = Theme.of(context);
    final selected = _appFilter == value;
    return Builder(
      key: ValueKey(value),
      builder: (tabContext) => Semantics(
        selected: selected,
        button: true,
        label: label,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            setState(() => _appFilter = value);
            Scrollable.ensureVisible(
              tabContext,
              alignment: .5,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
            );
          },
          child: Container(
            constraints: const BoxConstraints(minWidth: 48, maxWidth: 190),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Center(
              widthFactor: 1,
              child: Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: package == null
                        ? Text(
                            label,
                            style: theme.textTheme.titleSmall!.copyWith(
                              color: selected
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.onSurfaceVariant,
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          )
                        : Tooltip(
                            message: label,
                            child: AppIcon(
                              packageName: package,
                              size: 22,
                              color: selected
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                  ),
                  if (selected)
                    PositionedDirectional(
                      start: 0,
                      end: 0,
                      bottom: 1,
                      child: Container(
                        height: 3,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _menu() {
    PopupMenuItem<_InboxMenu> action(
      _InboxMenu item,
      IconData icon,
      String label, {
      int unread = 0,
    }) => PopupMenuItem(
      value: item,
      child: Row(
        children: [
          Icon(
            icon,
            size: 21,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 14),
          Expanded(child: Text(label)),
          if (unread != 0)
            Badge(
              backgroundColor: Theme.of(context).colorScheme.primary,
              textColor: Theme.of(context).colorScheme.onPrimary,
              label: unread < 0 ? null : Text(unread > 99 ? '99+' : '$unread'),
            ),
        ],
      ),
    );
    return PopupMenuButton<_InboxMenu>(
      tooltip: tr('Diğer'),
      icon: const Icon(Icons.more_vert_rounded),
      position: PopupMenuPosition.under,
      constraints: const BoxConstraints(minWidth: 224, maxWidth: 300),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      onSelected: _onMenu,
      itemBuilder: (_) => [
        action(_InboxMenu.phone, Icons.call_outlined, tr('Telefon ve SMS')),
        action(
          _InboxMenu.merge,
          Icons.people_alt_outlined,
          tr('Sohbetleri birleştir'),
        ),
        action(
          _InboxMenu.saved,
          Icons.bookmark_border_rounded,
          tr('Kaydedilenler'),
        ),
        action(
          _InboxMenu.archive,
          Icons.archive_outlined,
          _archivedCount > 0
              ? tr('Arşiv ({archivedCount})', {'archivedCount': _archivedCount})
              : tr('Arşiv'),
        ),
        const PopupMenuDivider(),
        action(_InboxMenu.settings, Icons.settings_outlined, tr('Ayarlar')),
        action(
          _InboxMenu.more,
          Icons.tune_rounded,
          tr('Diğer'),
          unread: widget.webUnread,
        ),
      ],
    );
  }

  Future<void> _open(Conversation c) =>
      _push(ChatScreen(bridge: widget.bridge, conversation: c));

  /// Kişi satırı: yanıt en son yazışılan uygulamadan.
  // Keep ephemeral provider rows out of store mutations, including merges.
  List<Conversation> _appMembers(InboxEntry entry) => [
    for (final m in entry.members) ?_apps[m.key],
  ];

  Future<void> _openEntry(InboxEntry entry) async {
    final apps = _appMembers(entry);
    if (apps.isEmpty ||
        (_appFilter == tr('Aramalar') &&
            entry.members.any((m) => m.packageName == callPackage))) {
      final destination =
          entry.members
              .where((c) => MessagingApp.of(c.packageName).name == _appFilter)
              .firstOrNull ??
          entry.latest;
      final record = _device.rows[destination.key];
      if (record != null) {
        await _push(
          PhoneScreen(
            bridge: widget.bridge,
            initial: record,
            openChat: _openByKey,
            knownLinks: () => _device.links,
          ),
        );
      }
      return;
    }
    await _push(
      ChatScreen(
        bridge: widget.bridge,
        conversation: preferredMember(apps),
        members: apps,
      ),
    );
  }

  Future<void> _entryActions(InboxEntry item) async {
    final apps = _appMembers(item);
    if (apps.isEmpty) {
      final sms = item.members
          .where((c) => c.packageName == smsPackage)
          .firstOrNull;
      if (sms == null || _device.rows[sms.key]?['number'] == null) {
        return _openEntry(item);
      }
      final merged = await showMergeChats(context, widget.bridge, anchor: sms);
      if (mounted && merged != null) await _load();
      return;
    }
    final entry = groupByPerson(apps).single;
    final changed = entry.isPerson
        ? await showPersonActions(context, widget.bridge, entry)
        : await showConversationActions(context, widget.bridge, entry.latest);
    if (changed) await _load();
  }

  Future<void> _mergeSuggestion(Conversation a, Conversation b) async {
    if (a.personId != null || b.personId != null) {
      final result = await showMergeChats(
        context,
        widget.bridge,
        anchor: a,
        suggestion: b,
      );
      if (mounted && result != null) await _load();
      return;
    }
    final name = personNameFor(a, b);
    try {
      await widget.bridge.mergePeople([a.key, b.key], name: name);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(tr('Bir hata oluştu.'))));
      await _load();
      return;
    }
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            '{name} artık tek satırda: {name2} ve {name3} mesajları birlikte.',
            {
              'name': name,
              'name2': MessagingApp.of(a.packageName).name,
              'name3': MessagingApp.of(b.packageName).name,
            },
          ),
        ),
      ),
    );
  }

  Future<void> _dismissSuggestion(PersonSuggestion s) async {
    await widget.bridge.dismissPersonSuggestion(s.a, s.b);
    await _load();
  }

  Future<void> _onMenu(_InboxMenu item) async {
    switch (item) {
      case _InboxMenu.more:
        final selected = await showModalBottomSheet<_InboxMenu>(
          context: context,
          useSafeArea: true,
          builder: (context) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.insights_outlined),
                  title: Text(tr('İstatistikler')),
                  onTap: () => Navigator.pop(context, _InboxMenu.statistics),
                ),
                if (widget.web != null)
                  ListTile(
                    leading: const Icon(Icons.apps_outlined),
                    title: Text(tr('Servisler')),
                    trailing: widget.webUnread == 0
                        ? null
                        : Badge(
                            label: widget.webUnread < 0
                                ? null
                                : Text('${widget.webUnread}'),
                          ),
                    onTap: () => Navigator.pop(context, _InboxMenu.services),
                  ),
                ListTile(
                  leading: const Icon(Icons.auto_mode_outlined),
                  title: Text(tr('Kurallar')),
                  onTap: () => Navigator.pop(context, _InboxMenu.rules),
                ),
                ListTile(
                  leading: const Icon(Icons.done_all_rounded),
                  title: Text(tr('Tümünü okundu say')),
                  onTap: () => Navigator.pop(context, _InboxMenu.markAllRead),
                ),
              ],
            ),
          ),
        );
        if (selected != null && mounted) await _onMenu(selected);
      case _InboxMenu.merge:
        final merged = await showMergeChats(context, widget.bridge);
        if (!mounted || merged == null) return;
        setState(() {
          _type = _ChatType.all;
          _appFilter = null;
        });
        await _load();
      case _InboxMenu.phone:
        await _push(
          PhoneScreen(
            bridge: widget.bridge,
            openChat: _openByKey,
            knownLinks: () => _device.links,
          ),
        );
      case _InboxMenu.saved:
        await _push(
          StarredScreen(bridge: widget.bridge, onOpen: _openFromScreen),
        );
      case _InboxMenu.statistics:
        await _push(
          SummaryScreen(bridge: widget.bridge, onOpen: _openFromScreen),
        );
      case _InboxMenu.services:
        await _push(
          ServicesScreen(
            bridge: widget.web!,
            inboxChanges: widget.bridge.changes,
          ),
        );
      case _InboxMenu.rules:
        await _push(RulesScreen(bridge: widget.bridge));
      case _InboxMenu.settings:
        await _push(SettingsScreen(bridge: widget.bridge));
      case _InboxMenu.markAllRead:
        await widget.bridge.markAllRead();
        await _load();
      case _InboxMenu.archive:
        await _push(ArchiveScreen(bridge: widget.bridge));
    }
  }

  Future<void> _push(Widget screen) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => screen));
    await _load();
  }
}

enum _ChatType { all, groups, direct }

enum _InboxMenu {
  more,
  phone,
  merge,
  saved,
  statistics,
  services,
  rules,
  settings,
  markAllRead,
  archive,
}

class _EmptyInbox extends StatelessWidget {
  const _EmptyInbox();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 48, 32, 32),
      child: Column(
        children: [
          Icon(
            Icons.mark_chat_unread_outlined,
            size: 72,
            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
          ),
          const SizedBox(height: 16),
          Text(tr('Henüz mesaj yok'), style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(
            tr(
              'WhatsApp, Instagram, Discord gibi uygulamalardan yeni mesaj geldikçe burada toplanır; eski mesajlar görünmez. Telegram\'ı Ayarlar\'dan bağlarsanız geçmişi de gelir.',
            ),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// "Bildirimleri birleştir" önerisi: OneChat'in asıl farkı.
class _UnifiedPromo extends StatelessWidget {
  const _UnifiedPromo({required this.onEnable, required this.onDismiss});

  final VoidCallback onEnable;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppTheme.brand,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.notifications_active_outlined,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tr('Bildirimleri birleştir'),
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: Colors.white,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: onDismiss,
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Colors.white70,
                    ),
                    tooltip: tr('Kapat'),
                  ),
                ],
              ),
              Text(
                tr(
                  'Her uygulamanın ayrı bildirimi yerine tek tip OneChat bildirimleri: kişi fotoğrafı, doğrudan yanıt ve kurallarınla birlikte.',
                ),
                style: TextStyle(color: Colors.white),
              ),
              const SizedBox(height: 12),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: AppTheme.brand,
                ),
                onPressed: onEnable,
                child: Text(tr('Aç')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// İzin verilmiş ama sistem bildirim servisini bağlamamış: hiçbir mesaj
/// yakalanmıyor. En sık sebep üreticinin arka plan kısıtlamaları.
class ServiceWarning extends StatelessWidget {
  const ServiceWarning({
    super.key,
    required this.xiaomi,
    required this.onOpenAutostart,
    required this.onOpenAppSettings,
    required this.onRebind,
  });

  final bool xiaomi;
  final VoidCallback onOpenAutostart;
  final VoidCallback onOpenAppSettings;
  final VoidCallback onRebind;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: scheme.onErrorContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr('Bildirim servisi çalışmıyor'),
                    style: textTheme.titleMedium?.copyWith(
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              xiaomi
                  ? tr(
                      'Yeni mesajlar şu an yakalanmıyor. Xiaomi uygulamayı arka planda engelliyor: Otomatik başlatma iznini açın ve uygulama ayarlarında pil tasarrufunu "Kısıtlama yok" yapın. Ardından "Yeniden bağla"ya dokunun.',
                    )
                  : tr(
                      'Yeni mesajlar şu an yakalanmıyor. Telefon uygulamayı arka planda kapatmış olabilir: uygulama ayarlarında pil kısıtlamasını kaldırın, ardından "Yeniden bağla"ya dokunun.',
                    ),
              style: TextStyle(color: scheme.onErrorContainer),
            ),
            Wrap(
              spacing: 4,
              children: [
                if (xiaomi)
                  TextButton(
                    onPressed: onOpenAutostart,
                    child: Text(tr('Otomatik başlatma')),
                  ),
                TextButton(
                  onPressed: onOpenAppSettings,
                  child: Text(tr('Uygulama ayarları')),
                ),
                TextButton(
                  onPressed: onRebind,
                  child: Text(tr('Yeniden bağla')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// "Aynı kişi mi?": farklı uygulamalarda adı ya da numarası aynı iki sohbet.
class PersonSuggestionCard extends StatelessWidget {
  const PersonSuggestionCard({
    super.key,
    required this.a,
    required this.b,
    required this.reason,
    required this.onMerge,
    required this.onDismiss,
  });

  final Conversation a;
  final Conversation b;
  final String reason;
  final VoidCallback onMerge;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget side(Conversation c) => Expanded(
      child: Column(
        children: [
          ConversationAvatar(
            title: c.title,
            packageName: c.packageName,
            avatarPath: c.avatarPath,
            size: 44,
          ),
          const SizedBox(height: 6),
          Text(
            c.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelLarge,
          ),
          Text(
            MessagingApp.of(c.packageName).name,
            style: theme.textTheme.labelSmall?.copyWith(color: scheme.outline),
          ),
        ],
      ),
    );
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      color: scheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.people_alt_outlined, color: scheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr('Aynı kişi mi?'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              reason == 'phone'
                  ? tr(
                      'Telefon numaraları aynı. Birleştirirseniz mesajları tek satırda, tek zaman çizgisinde görürsünüz.',
                    )
                  : tr(
                      'Adları aynı. Birleştirirseniz mesajları tek satırda, tek zaman çizgisinde görürsünüz.',
                    ),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                side(a),
                Icon(Icons.add_link_rounded, color: scheme.outline),
                side(b),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: onDismiss,
                  child: Text(tr('Farklı kişiler')),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: onMerge, child: Text(tr('Birleştir'))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
