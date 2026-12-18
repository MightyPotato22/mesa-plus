// Tanıtım görselleri için İngilizce ekranlar (uydurma örnek veriler):
// build/promo/*.png. Üretildi: screens_test.dart'tan (örnek veriler İngilizce).
// Çerçeve ve başlıklar: python tool/branding/make_promo.py
// Normal test paketinin parçası değil (test/ dışında olduğu için analizci
// test yardımcılarını tanımıyor, aşağıdaki ignore bunun için):
//   flutter test test_screens/promo_test.dart
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:async';
import 'package:mesaj_merkezi/screens/migration_screen.dart';
import 'package:mesaj_merkezi/screens/phone_screen.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:mesaj_merkezi/screens/history_import_screen.dart';
import 'package:mesaj_merkezi/screens/notification_sources_screen.dart';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mesaj_merkezi/core/app_scope.dart';
import 'package:mesaj_merkezi/core/bridge.dart';
import 'package:mesaj_merkezi/core/lock.dart';
import 'package:mesaj_merkezi/core/models.dart';
import 'package:mesaj_merkezi/core/rules.dart';
import 'package:mesaj_merkezi/core/settings.dart';
import 'package:mesaj_merkezi/core/telegram.dart';
import 'package:mesaj_merkezi/core/web_services.dart';
import 'package:mesaj_merkezi/l10n/l10n.dart';
import 'package:mesaj_merkezi/screens/chat_screen.dart';
import 'package:mesaj_merkezi/screens/merge_chats_screen.dart';
import 'package:mesaj_merkezi/screens/home_screen.dart';
import 'package:mesaj_merkezi/screens/summary_screen.dart';
import 'package:mesaj_merkezi/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screen_fonts.dart';

final _out = Directory('build/promo');
final _now = DateTime.now();

DateTime _ago({int days = 0, int hours = 0, int minutes = 0}) =>
    _now.subtract(Duration(days: days, hours: hours, minutes: minutes));

Conversation _c(
  String title,
  String package,
  String last,
  DateTime time, {
  int unread = 0,
  int? personId,
  bool pinned = false,
  bool important = false,
  bool group = false,
}) => Conversation(
  key: '$package|$title',
  packageName: package,
  title: title,
  isGroup: group,
  lastText: last,
  lastTime: time,
  unread: unread,
  personId: personId,
  pinned: pinned,
  important: important,
  canReply: true,
);

final _inbox = [
  _c(
    'Emma Wilson',
    'com.whatsapp',
    'I’ll bring the picnic blanket.',
    _ago(minutes: 4),
    unread: 2,
    personId: 1,
    pinned: true,
  ),
  _c(
    'Emma Wilson',
    'org.telegram.messenger',
    'Meet at the pier?',
    _ago(minutes: 45),
    personId: 1,
  ),
  _c(
    'Project Team',
    'org.telegram.messenger',
    'Liam: Uploaded the deck, can you check?',
    _ago(minutes: 18),
    unread: 5,
    group: true,
    important: true,
  ),
  _c(
    'Noah Carter',
    'com.instagram.android',
    'That photo looks amazing 😍',
    _ago(hours: 1),
  ),
  _c(
    'Game Night',
    'web:discord',
    "Ava: Who's in tonight?",
    _ago(hours: 2),
    unread: 12,
    group: true,
  ),
  _c(
    'Mom',
    'com.whatsapp',
    "Dinner's ready, when are you coming?",
    _ago(hours: 5),
  ),
  _c(
    'Olivia Brown',
    'com.google.android.apps.messaging',
    "Sure, let's talk tomorrow",
    _ago(days: 1),
  ),
  _c(
    'Campus News',
    'org.telegram.messenger',
    'Library is closed on Saturday',
    _ago(days: 2),
    group: true,
  ),
  _c('Lucas', 'com.facebook.orca', 'See you 👋', _ago(days: 4)),
];

Message _m(
  String id,
  String text,
  DateTime time, {
  bool out = false,
  bool read = false,
  String? sender = 'Emma Wilson',
  String? mediaPath,
  String? senderPhoto,
  String? ownReaction,
  String? kind,
}) => Message(
  id: id,
  sender: out ? null : sender,
  text: text,
  time: time,
  outgoing: out,
  read: read,
  mediaPath: mediaPath,
  senderAvatarPath: senderPhoto,
  ownReaction: ownReaction,
  mediaKind: kind,
);

const _demoServices = [
  WebService(
    id: 'discord',
    catalogId: 'discord',
    name: 'Discord',
    url: 'https://discord.com/app',
    color: Color(0xFF5865F2),
    unread: 12,
    loaded: true,
  ),
  WebService(
    id: 'slack',
    catalogId: 'slack',
    name: 'Slack',
    url: 'https://app.slack.com/client',
    color: Color(0xFF611F69),
    unread: WebService.unreadDot,
    loaded: true,
  ),
  WebService(
    id: 'x',
    catalogId: 'x',
    name: 'X',
    url: 'https://x.com/messages',
    color: Color(0xFF536471),
    loaded: true,
  ),
  WebService(
    id: 'snapchat',
    catalogId: 'snapchat',
    name: 'Snapchat',
    url: 'https://web.snapchat.com/',
    color: Color(0xFFE6C800),
    unread: 2,
    loaded: true,
  ),
  WebService(
    id: 'teams',
    catalogId: 'teams',
    name: 'Teams',
    url: 'https://teams.microsoft.com/',
    color: Color(0xFF6264A7),
    background: false,
  ),
];

class _DemoWeb implements WebBridge {
  @override
  Future<List<NotificationSource>> notificationSources() async => const [
    NotificationSource(
      packageName: 'example.marketplace',
      name: 'OLX',
      mode: 'messages',
    ),
    NotificationSource(packageName: 'example.books', name: 'Books'),
    NotificationSource(packageName: 'example.calendar', name: 'Calendar'),
    NotificationSource(packageName: 'example.mail', name: 'Mail'),
    NotificationSource(packageName: 'example.music', name: 'Music'),
    NotificationSource(packageName: 'example.news', name: 'News'),
    NotificationSource(packageName: 'example.photos', name: 'Photos'),
    NotificationSource(packageName: 'example.tickets', name: 'Tickets'),
  ];

  @override
  Stream<void> get changes => const Stream.empty();
  @override
  Future<List<WebService>> services() async {
    WebRegistry.update(_demoServices);
    return _demoServices;
  }

  @override
  Future<List<WebCatalogItem>> catalog() async => const [
    WebCatalogItem(id: 'discord', name: 'Discord', color: Color(0xFF5865F2)),
    WebCatalogItem(
      id: 'instagram',
      name: 'Instagram',
      color: Color(0xFFE1306C),
      appInstalled: true,
    ),
    WebCatalogItem(
      id: 'messenger',
      name: 'Messenger',
      color: Color(0xFF0084FF),
    ),
    WebCatalogItem(id: 'slack', name: 'Slack', color: Color(0xFF611F69)),
    WebCatalogItem(id: 'x', name: 'X', color: Color(0xFF536471)),
    WebCatalogItem(id: 'linkedin', name: 'LinkedIn', color: Color(0xFF0A66C2)),
    WebCatalogItem(id: 'reddit', name: 'Reddit', color: Color(0xFFFF4500)),
    WebCatalogItem(id: 'snapchat', name: 'Snapchat', color: Color(0xFFE6C800)),
    WebCatalogItem(id: 'tiktok', name: 'TikTok', color: Color(0xFF010101)),
    WebCatalogItem(id: 'teams', name: 'Teams', color: Color(0xFF6264A7)),
  ];
  @override
  Future<bool> profilesSupported() async => true;

  @override
  Future<List<InstalledApp>> apps() async => const [
    InstalledApp(
      packageName: 'com.whatsapp',
      name: 'WhatsApp',
      color: Color(0xFF25D366),
      unread: 2,
    ),
    InstalledApp(
      packageName: 'org.telegram.messenger',
      name: 'Telegram',
      color: Color(0xFF229ED9),
      unread: 5,
    ),
    InstalledApp(
      packageName: 'com.instagram.android',
      name: 'Instagram',
      color: Color(0xFFE1306C),
    ),
    InstalledApp(
      packageName: 'com.snapchat.android',
      name: 'Snapchat',
      color: Color(0xFFE6C800),
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MergeDemo extends _DemoBridge {
  @override
  Future<Object?> phone(String method, [Map<String, Object?>? args]) async {
    if (method != 'deviceInbox') return super.phone(method, args);
    const number = '+12025550143';
    return {
      'names': {number: 'Emma Wilson'},
      'texts': [
        {
          'number': number,
          'match': number,
          'type': 1,
          'source': 'SMS',
          'body': 'See you by the water.',
          'time': _ago(minutes: 3).millisecondsSinceEpoch,
        },
      ],
    };
  }

  final accounts = [
    _c('Emma Wilson', 'com.whatsapp', '', _ago(minutes: 1)),
    _c('Emma Wilson', 'com.facebook.orca', '', _ago(minutes: 2)),
    _c('emma.wilson', 'com.instagram.android', '', _ago(minutes: 3)),
    _c('Em Wilson', 'org.telegram.messenger', '', _ago(minutes: 4)),
    _c('em.draws', 'com.discord', '', _ago(minutes: 5)),
    ..._inbox.skip(3),
  ];
  @override
  Future<List<Conversation>> conversations({bool archived = false}) async =>
      archived ? const [] : accounts;
}

class _DemoBridge implements CoreBridge {
  @override
  Future<List<Uint8List>> pickExports() async => [
    for (final name in ['Julia Hart', 'Noah Park', 'Rae Chen'])
      utf8.encode(
        '18/10/25, 09:00 - Alex: Meet at the pier?\n18/10/25, 09:01 - $name: At 6?',
      ),
    utf8.encode(
      jsonEncode({
        'participants': [
          {'name': 'Alex'},
          {'name': 'Owen'},
        ],
        'messages': [
          {
            'sender_name': 'Alex',
            'timestamp_ms': 1640000001000,
            'content': 'Hey!',
          },
          {
            'sender_name': 'Owen',
            'timestamp_ms': 1640000002000,
            'content': 'Hello',
          },
        ],
      }),
    ),
  ];

  @override
  Future<Object?> phone(String method, [Map<String, Object?>? args]) async {
    const number = '+12025550143';
    return switch (method) {
      'status' => {'people': true, 'recent': true, 'texts': true},
      'contactNames' => {number: 'Emma Wilson'},
      'linked' =>
        !hasLink
            ? null
            : {
                'id': 1,
                'name': 'Emma Wilson',
                'number': number,
                'token': 'demo',
              },
      'people' => [
        for (final (i, name) in [
          'Ada Reed',
          'Ben Cooper',
          'Cleo James',
          'Emma Wilson',
          'Isla King',
          'Noah Carter',
          'Olivia Brown',
          'Riley Clark',
          'Tom Hall',
        ].indexed)
          {
            'id': i,
            'name': name,
            'number': '+1 202 555 014$i',
            'token': 'demo-$i',
          },
      ],
      'recent' => [
        {
          'number': number,
          'time': _ago(minutes: 9).millisecondsSinceEpoch,
          'source': 'call',
          'type': 3,
          'seconds': 0,
        },
        for (final (i, duration) in [83, 24, 246].indexed)
          {
            'number': number,
            'time': _ago(hours: 4 + 19 * i).millisecondsSinceEpoch,
            'source': 'call',
            'type': i.isEven ? 2 : 1,
            if (i == 2) 'status': 0,
            'seconds': duration,
          },
      ],
      'texts' => [
        {
          'number': number,
          'time': _ago(minutes: 4).millisecondsSinceEpoch,
          'source': 'SMS',
          'type': 1,
          'body': 'See you by the water.',
        },
        for (final (i, body) in [
          'Perfect, I’ll bring a blanket.',
          'Yes! I can meet you there around six.',
          'Are we still going to the pier tonight?',
          'The weather looks good tomorrow.',
        ].indexed)
          {
            'number': number,
            'time': _ago(
              minutes: 8 + i * 5,
              days: i == 3 ? 1 : 0,
            ).millisecondsSinceEpoch,
            'source': 'SMS',
            'type': i.isEven ? 2 : 1,
            if (i == 2) 'status': 0,
            'body': body,
          },
      ],
      _ => null,
    };
  }

  @override
  Future<Uint8List?> pickWhatsAppText() async =>
      utf8.encode("""18/10/2025, 09:00 - Emma Wilson: Want to meet at the pier?
18/10/2025, 09:02 - Alex: Yes! What should I bring?
18/10/2025, 09:04 - Emma Wilson: Just the picnic blanket.
18/10/2025, 09:06 - Alex: I can bring some coffee too.
18/10/2025, 09:08 - Emma Wilson: See you there!""");
  @override
  Future<int?> historyBoundary(String key) async =>
      DateTime(2025, 10, 18, 9, 8).millisecondsSinceEpoch;

  _DemoBridge({
    this.chat = const [],
    this.byKey = const {},
    this.hasLink = false,
  });
  final bool hasLink;
  final Map<String, List<Message>> byKey;

  final List<Message> chat;

  @override
  Future<List<WaitingPerson>> waiting() async => [
    WaitingPerson(
      key: 'com.whatsapp|Mom',
      title: 'Mom',
      packageName: 'com.whatsapp',
      lastTime: _ago(hours: 5),
      lastText: '',
    ),
    WaitingPerson(
      key: 'com.instagram.android|Noah Carter',
      title: 'Noah Carter',
      packageName: 'com.instagram.android',
      lastTime: _ago(hours: 1),
      lastText: '',
    ),
    WaitingPerson(
      key: 'com.google.android.apps.messaging|Olivia Brown',
      title: 'Olivia Brown',
      packageName: 'com.google.android.apps.messaging',
      lastTime: _ago(days: 1),
      lastText: '',
    ),
  ];

  @override
  Future<List<SnoozedConversation>> snoozed() async => [
    SnoozedConversation(
      key: 'com.whatsapp|Mom',
      title: 'Mom',
      packageName: 'com.whatsapp',
      until: _now.add(const Duration(hours: 3)),
    ),
  ];

  @override
  Future<WeeklyStats> stats({int days = 7}) async {
    String day(int ago) {
      final d = _now.subtract(Duration(days: ago));
      return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    }

    return WeeklyStats.fromMap({
      'perDay': [
        for (final (ago, n) in [
          (6, 84),
          (5, 120),
          (4, 96),
          (3, 143),
          (2, 77),
          (1, 168),
          (0, 52),
        ])
          {'day': day(ago), 'count': n},
      ],
      'perApp': [
        {'package': 'com.whatsapp', 'count': 412},
        {'package': 'org.telegram.messenger', 'count': 198},
        {'package': 'com.instagram.android', 'count': 86},
        {'package': 'web:discord', 'count': 44},
      ],
      'top': [
        {
          'key': 'a',
          'title': 'Emma Wilson',
          'package': 'com.whatsapp',
          'isGroup': false,
          'count': 132,
        },
        {
          'key': 'b',
          'title': 'Project Team',
          'package': 'org.telegram.messenger',
          'isGroup': true,
          'count': 98,
        },
        {
          'key': 'c',
          'title': 'Noah Carter',
          'package': 'com.instagram.android',
          'isGroup': false,
          'count': 61,
        },
        {
          'key': 'd',
          'title': 'Mom',
          'package': 'com.whatsapp',
          'isGroup': false,
          'count': 40,
        },
      ],
      'busiestHour': 21,
      'incoming': 488,
      'outgoing': 252,
      'people': 23,
      'deleted': 3,
    });
  }

  @override
  Stream<String> get changes => const Stream.empty();
  @override
  Stream<bool> get listenerStatusChanges => const Stream.empty();
  @override
  Stream<String> get openRequests => const Stream.empty();
  @override
  Future<String?> takeLaunchConversation() async => null;
  @override
  Future<ListenerStatus> listenerStatus() async =>
      const ListenerStatus(enabled: true, connected: true);
  @override
  Future<List<Conversation>> conversations({bool archived = false}) async =>
      archived ? const [] : _inbox;
  @override
  Future<int> archivedCount() async => 3;
  @override
  Future<AppSettings> settings() async =>
      const AppSettings(unifiedNotifications: true);
  // Kurulum listesi: Xiaomi, pil kısıtlaması açık, Telegram bağlı.
  @override
  Future<SystemHealth> health() async => const SystemHealth(
    listenerEnabled: true,
    listenerConnected: true,
    notificationsAllowed: true,
    batteryUnrestricted: true,
    micAllowed: true,
    xiaomi: false,
  );
  @override
  Future<TelegramStatus> telegramStatus() async => const TelegramStatus(
    configured: true,
    enabled: true,
    state: TelegramState.ready,
  );
  @override
  Future<List<Rule>> rules() async => const [
    Rule(
      id: 1,
      name: 'Night auto-reply',
      action: RuleAction.autoReply,
      replyText: "I'm asleep, I'll text you in the morning.",
      activeFrom: 23 * 60,
      activeTo: 8 * 60,
      recentFires: 4,
    ),
    Rule(
      id: 2,
      name: 'Mute the gaming group',
      action: RuleAction.mute,
      packages: {'com.discord'},
      includeGroups: true,
    ),
    Rule(
      id: 3,
      name: 'Mom is always important',
      action: RuleAction.important,
      senderContains: 'Mom',
      recentFires: 9,
    ),
  ];
  @override
  Future<List<Message>> messages(String key) async => byKey[key] ?? chat;
  @override
  Future<void> setActiveConversations(List<String> keys) async {}
  @override
  Future<bool> canReply(String key) async => true;
  @override
  Future<void> markRead(String key) async {}
  @override
  Future<void> setActiveConversation(String? key) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ThemeData _withEmoji(ThemeData theme) => theme.copyWith(
  textTheme: theme.textTheme.apply(
    fontFamilyFallback: const ['EmojiFallback', 'ArabicFallback'],
  ),
);

/// Örnek bir "fotoğraf": gün batımı degradesi.
Future<String> _demoPhoto() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const size = Size(600, 420);
  canvas.drawRect(
    Offset.zero & size,
    Paint()
      ..shader = ui.Gradient.linear(Offset.zero, Offset(0, size.height), [
        const Color(0xFFFF8A65),
        const Color(0xFF7E57C2),
      ]),
  );
  canvas.drawCircle(
    const Offset(420, 240),
    70,
    Paint()..color = const Color(0xFFFFE082),
  );
  final hills = Path()
    ..moveTo(0, 330)
    ..quadraticBezierTo(150, 260, 300, 320)
    ..quadraticBezierTo(450, 380, 600, 300)
    ..lineTo(600, 420)
    ..lineTo(0, 420)
    ..close();
  canvas.drawPath(hills, Paint()..color = const Color(0xFF283593));
  final image = await recorder.endRecording().toImage(600, 420);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  final temp = await Directory.systemTemp.createTemp('mesa-preview-');
  addTearDown(() => temp.delete(recursive: true));
  final file = File.fromUri(temp.uri.resolve('photo.png'));
  await file.writeAsBytes(png!.buffer.asUint8List());
  return file.path;
}

Future<void> _shoot(
  WidgetTester tester,
  String name,
  Widget home, {
  bool dark = false,
  bool amoled = false,
  Future<void> Function()? after,
  Map<String, Object> extraPrefs = const {},
}) async {
  SharedPreferences.setMockInitialValues({
    'ghost_hint_seen': true,
    'tip_index': 99,
    ...extraPrefs,
  });
  final prefs = await tester.runAsync(LocalPrefs.load);
  final boundary = GlobalKey();
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.625;
  tester.view.padding = const FakeViewPadding(top: 63, bottom: 42);
  tester.view.viewPadding = const FakeViewPadding(top: 63, bottom: 42);
  await tester.pumpWidget(
    RepaintBoundary(
      key: boundary,
      child: AppScope(
        prefs: prefs!,
        authenticator: _NoAuth(),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: currentLocale,
          supportedLocales: [for (final code in languages.keys) Locale(code)],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: _withEmoji(AppTheme.light()),
          darkTheme: _withEmoji(amoled ? AppTheme.amoled() : AppTheme.dark()),
          themeMode: dark || amoled ? ThemeMode.dark : ThemeMode.light,
          home: home is ChatScreen || home is PhoneScreen
              ? const Scaffold()
              : home,
          initialRoute: home is ChatScreen || home is PhoneScreen
              ? '/chat'
              : '/',
          routes: {
            if (home is ChatScreen || home is PhoneScreen) '/chat': (_) => home,
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (after != null) await after();
  // Gömülü simgeler (Image.asset) gerçek zamanda çözülür; beklenmezse boş çıkar.
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
  }
  await tester.runAsync(() async {
    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await render.toImage(pixelRatio: 2.625);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    _out.createSync(recursive: true);
    File('${_out.path}/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

class _NoAuth implements Authenticator {
  @override
  Future<bool> authenticate(String reason) async => true;
  @override
  Future<bool> isAvailable() async => true;
}

void main() {
  setUpAll(() async {
    await loadScreenFonts();
    debugSetLanguage('en');
  });
  tearDownAll(() => debugSetLanguage('tr'));

  Conversation chatOf(String title, String package, {bool group = false}) =>
      _c(title, package, '', _now, group: group);

  testWidgets('tanıtım', (tester) async {
    // Gerçek gölgeler (testte varsayılan: düz siyah kenar).
    debugDisableShadows = false;
    final photo = (await tester.runAsync(_demoPhoto))!;
    await tester.runAsync(() async {
      final loaded = Completer<void>();
      FileImage(File(photo))
          .resolve(ImageConfiguration.empty)
          .addListener(
            ImageStreamListener(
              (_, _) => loaded.complete(),
              onError: (e, _) => loaded.completeError(e),
            ),
          );
      await loaded.future;
    });
    final direct = [
      _m('1', 'Hey! Any plans tonight?', _ago(days: 1, hours: 3)),
      _m('2', 'Not yet, why?', _ago(days: 1, hours: 3), out: true),
      _m(
        '3',
        'A new place opened by the beach, want to go?',
        _ago(minutes: 42),
      ),
      _m(
        '4',
        'This is the view',
        _ago(minutes: 41),
        mediaPath: photo,
        kind: 'photo',
      ),
      _m('5', 'Wow, that looks amazing', _ago(minutes: 20), out: true),
      _m('6', 'What time should we meet?', _ago(minutes: 20), out: true),
      _m('7', 'Around 8, see you there', _ago(minutes: 4)),
    ];
    final group = [
      _m(
        '1',
        'We present tomorrow at 10',
        _ago(hours: 2),
        sender: 'Liam',
        senderPhoto: photo,
      ),
      _m('2', "Who's preparing the slides?", _ago(hours: 2), sender: 'Sophie'),
      _m('3', "I'll handle it", _ago(hours: 1), out: true),
      _m('4', 'Great, thanks!', _ago(minutes: 50), sender: 'Sophie'),
      _m(
        '4a',
        'I’ll send the notes.',
        _ago(minutes: 49),
        sender: 'Sophie',
        ownReaction: '❤️',
      ),
      _m(
        '5',
        'Uploaded the deck, can you check?',
        _ago(minutes: 18),
        sender: 'Liam',
        senderPhoto: photo,
      ),
    ];
    Future<void> more() async {
      await tester.tap(find.byTooltip(tr('Diğer')));
      await tester.pumpAndSettle();
    }

    Future<void> tab(String label) async {
      await more();
      if (label == 'Servisler' || label == 'Kurallar') {
        await tester.tap(find.text(tr('Diğer')));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text(tr(label)));
      await tester.pumpAndSettle();
    }

    await _shoot(
      tester,
      'sources',
      NotificationSourcesScreen(bridge: _DemoWeb()),
      dark: true,
    );
    await _shoot(
      tester,
      'source_settings',
      NotificationSourcesScreen(bridge: _DemoWeb()),
      dark: true,
      after: () async {
        await tester.tap(find.text('OLX'));
        await tester.pumpAndSettle();
      },
    );
    await _shoot(
      tester,
      'inbox',
      HomeScreen(bridge: _DemoBridge(), web: _DemoWeb()),
    );
    await _shoot(
      tester,
      'inbox_bottom',
      HomeScreen(bridge: _DemoBridge(), web: _DemoWeb()),
      amoled: true,
      extraPrefs: {'inbox_bar_bottom': true},
      after: () async {
        await tester.tap(find.byTooltip(tr('Sohbet türü')));
        await tester.pumpAndSettle();
      },
    );
    await _shoot(
      tester,
      'import_guide',
      MigrationScreen(bridge: _DemoBridge()),
      amoled: true,
      after: () async {
        await tester.tap(find.text('WhatsApp'));
        await tester.pumpAndSettle();
      },
    );
    await _shoot(
      tester,
      'inbox_dark',
      HomeScreen(bridge: _DemoBridge(), web: _DemoWeb()),
      dark: true,
    );
    await _shoot(
      tester,
      'amoled',
      HomeScreen(bridge: _DemoBridge(), web: _DemoWeb()),
      amoled: true,
    );
    await _shoot(
      tester,
      'menu',
      HomeScreen(bridge: _DemoBridge(), web: _DemoWeb()),
      amoled: true,
      after: more,
    );
    await _shoot(
      tester,
      'search',
      HomeScreen(bridge: _DemoBridge(), web: _DemoWeb()),
      amoled: true,
      after: () async {
        await tester.tap(find.byTooltip(tr('Tüm mesajlarda ara')));
        await tester.pumpAndSettle();
      },
    );
    await _shoot(
      tester,
      'theme',
      HomeScreen(bridge: _DemoBridge(), web: _DemoWeb()),
      dark: true,
      extraPrefs: const {'theme_choice': 'dark'},
      after: () async {
        await tab('Ayarlar');
        await tester.tap(find.text(tr('Tema')));
        await tester.pumpAndSettle();
      },
    );
    await _shoot(
      tester,
      'chat_amoled',
      ChatScreen(
        bridge: _DemoBridge(chat: direct),
        conversation: chatOf('Emma Wilson', 'com.whatsapp'),
      ),
      amoled: true,
    );
    await _shoot(
      tester,
      'reactions',
      ChatScreen(
        bridge: _DemoBridge(
          chat: [
            ...direct,
            _m(
              '8',
              'Emma Wilson reacted ❤️ to:What time should we meet?',
              _ago(minutes: 3),
            ),
            _m('9', 'I’ll save you a seat.', _ago(minutes: 2), out: true),
            _m(
              '10',
              'Emma Wilson reacted 👍 to “I’ll save you a seat.”',
              _ago(minutes: 1),
            ),
          ],
        ),
        conversation: chatOf('Emma Wilson', 'com.whatsapp'),
      ),
      amoled: true,
    );
    await _shoot(
      tester,
      'migration',
      MigrationScreen(bridge: _DemoBridge()),
      amoled: true,
      after: () async {
        await tester.runAsync(() async {
          await tester.tap(find.text(tr('Dosyaları seç')));
          for (var i = 0; i < 80; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
            if (tester.binding.hasScheduledFrame) await tester.pump();
            if (find.text('Alex · Julia Hart').evaluate().isNotEmpty) break;
          }
        });
        await tester.pumpAndSettle();
        for (final name in [
          'Alex · Julia Hart',
          'Alex',
          tr('Yeni, salt okunur sohbet'),
          tr('Listeye ekle'),
        ]) {
          await tester.tap(find.text(name).first);
          await tester.pumpAndSettle();
        }
      },
    );
    await _shoot(
      tester,
      'phone_contacts',
      PhoneScreen(bridge: _DemoBridge()),
      amoled: true,
    );
    await _shoot(
      tester,
      'phone_timeline',
      PhoneScreen(
        bridge: _DemoBridge(
          hasLink: true,
          chat: direct.where((m) => m.text.isNotEmpty).toList(),
        ),
        chat: chatOf('Emma Wilson', 'com.whatsapp'),
      ),
      amoled: true,
    );
    await _shoot(
      tester,
      'linked_messages',
      ChatScreen(
        bridge: _DemoBridge(
          hasLink: true,
          chat: [
            _m(
              'app-one',
              'I found a quiet spot near the bridge.',
              _ago(minutes: 12),
            ),
            _m('app-two', 'That sounds great.', _ago(minutes: 8), out: true),
          ],
        ),
        conversation: chatOf('Emma Wilson', 'com.whatsapp'),
      ),
      amoled: true,
    );
    for (final isCall in [false, true]) {
      await _shoot(
        tester,
        isCall ? 'phone_calls' : 'phone_messages',
        PhoneScreen(
          bridge: _DemoBridge(),
          initial: {
            'number': '+12025550143',
            'source': isCall ? 'call' : 'SMS',
          },
        ),
        amoled: true,
      );
    }
    await _shoot(
      tester,
      'history_preview',
      HistoryImportScreen(
        bridge: _DemoBridge(),
        chat: chatOf('Emma Wilson', 'com.whatsapp'),
      ),
      amoled: true,
      after: () async {
        await tester.runAsync(() async {
          await tester.tap(find.text(tr('Dosya seç')));
          for (var i = 0; i < 80; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
            if (tester.binding.hasScheduledFrame) {
              await tester.pump();
              if (find.byType(ChoiceChip).evaluate().isNotEmpty) break;
            }
          }
        });
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ChoiceChip, 'Alex'));
        await tester.pumpAndSettle();
      },
    );
    for (final review in [false, true]) {
      final demo = _MergeDemo();
      await _shoot(
        tester,
        review ? 'merge_review' : 'merge_chats',
        MergeChatsScreen(bridge: demo, anchor: demo.accounts.first),
        dark: true,
        after: () async {
          await tester.tap(
            find.byKey(const ValueKey('merge-device|sms|+12025550143')),
          );
          await tester.pumpAndSettle();
          for (final c in demo.accounts.skip(1).take(3)) {
            await tester.tap(find.byKey(ValueKey('merge-${c.key}')));
            await tester.pumpAndSettle();
          }
          if (review) {
            await tester.tap(find.text("${tr('Devam')} (5)"));
            await tester.pumpAndSettle();
          }
        },
      );
    }
    for (final preview in ['merged', 'merged_dark', 'send_options']) {
      await _shoot(
        tester,
        preview,
        ChatScreen(
          bridge: _DemoBridge(
            byKey: {
              _inbox[1].key: [
                _m(
                  'tg-77-1',
                  'Still up for a walk by the water?',
                  _ago(minutes: 65),
                ),
                _m(
                  'tg-77-2',
                  'Definitely. I can leave work a little early.',
                  _ago(minutes: 61),
                  out: true,
                  read: true,
                ),
                _m('tg-77-3', 'Meet at the pier?', _ago(minutes: 45)),
                _m(
                  'tg-77-4',
                  'Perfect. I’ll grab something for dinner on the way.',
                  _ago(minutes: 38),
                  out: true,
                ),
              ],
              _inbox[0].key: [
                _m(
                  '5',
                  'How about the little bakery by the station?',
                  _ago(minutes: 27),
                ),
                _m(
                  '6',
                  'Good idea. Two focaccias?',
                  _ago(minutes: 20),
                  out: true,
                ),
                _m('7', 'Yes, the rosemary ones!', _ago(minutes: 7)),
                _m('8', 'I’ll bring the picnic blanket.', _ago(minutes: 4)),
              ],
            },
          ),
          conversation: _inbox.first,
          members: _inbox.take(2).toList(),
        ),
        dark: preview != 'merged',
        after: () async {
          await tester.enterText(find.byType(TextField), 'See you there!');
          await tester.pumpAndSettle();
          if (preview == 'send_options') {
            await tester.longPress(find.byKey(const ValueKey('composer-send')));
            await tester.pumpAndSettle();
          }
        },
      );
    }
    await _shoot(
      tester,
      'chat',
      ChatScreen(
        bridge: _DemoBridge(chat: direct),
        conversation: chatOf('Emma Wilson', 'com.whatsapp'),
      ),
    );
    await _shoot(
      tester,
      'react_picker',
      ChatScreen(
        bridge: _DemoBridge(chat: group),
        conversation: chatOf('Project Team', 'com.whatsapp', group: true),
      ),
      amoled: true,
      after: () async {
        await tester.longPress(find.text('Great, thanks!'));
        await tester.pumpAndSettle();
      },
    );
    await _shoot(
      tester,
      'group_dark',
      ChatScreen(
        bridge: _DemoBridge(chat: group),
        conversation: chatOf(
          'Project Team',
          'org.telegram.messenger',
          group: true,
        ),
      ),
      dark: true,
      extraPrefs: {'ghost_hint_seen': true},
    );
    await _shoot(
      tester,
      'services',
      HomeScreen(bridge: _DemoBridge(), web: _DemoWeb()),
      after: () => tab('Servisler'),
    );
    await _shoot(
      tester,
      'rules',
      HomeScreen(bridge: _DemoBridge(), web: _DemoWeb()),
      after: () => tab('Kurallar'),
    );
    await _shoot(tester, 'summary', SummaryScreen(bridge: _DemoBridge()));
    await _shoot(
      tester,
      'language',
      HomeScreen(bridge: _DemoBridge(), web: _DemoWeb()),
      after: () async {
        await tab('Ayarlar');
        await tester.tap(find.text(tr('Uygulamanın dili')));
        await tester.pumpAndSettle();
      },
    );
    for (final lang in ['ar', 'ru', 'es']) {
      debugSetLanguage(lang);
      await _shoot(
        tester,
        'inbox_$lang',
        HomeScreen(bridge: _DemoBridge(), web: _DemoWeb()),
      );
    }
    debugSetLanguage('en');
    debugDisableShadows = true;
  });
}
