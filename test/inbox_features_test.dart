import 'package:mesaj_merkezi/core/app_scope.dart';
import 'package:mesaj_merkezi/core/lock.dart';
import 'package:mesaj_merkezi/core/reload_queue.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mesaj_merkezi/core/bridge.dart';
import 'package:mesaj_merkezi/core/models.dart';
import 'package:mesaj_merkezi/core/rules.dart';
import 'package:mesaj_merkezi/core/settings.dart';
import 'package:mesaj_merkezi/screens/inbox_screen.dart';
import 'package:mesaj_merkezi/screens/home_screen.dart';
import 'package:mesaj_merkezi/core/web_services.dart';
import 'package:mesaj_merkezi/screens/rule_edit_screen.dart';
import 'package:mesaj_merkezi/screens/search_screen.dart';

Conversation _conversation({bool pinned = false}) => Conversation(
  key: 'com.whatsapp|Ali',
  packageName: 'com.whatsapp',
  title: 'Ali',
  isGroup: false,
  lastText: 'Selam',
  lastTime: DateTime(2026, 10, 10, 12),
  unread: 2,
  pinned: pinned,
  canReply: true,
);

class _FakeBridge implements CoreBridge {
  final calls = <String>[];
  final searches = <String>[];
  Completer<void>? searchGate;
  final saved = <Rule>[];
  List<Conversation> inbox = [_conversation()];

  @override
  Stream<String> get changes => const Stream.empty();

  @override
  Stream<bool> get listenerStatusChanges => const Stream.empty();

  @override
  Future<ListenerStatus> listenerStatus() async =>
      const ListenerStatus(enabled: true, connected: true);

  @override
  Future<List<Conversation>> conversations({bool archived = false}) async =>
      archived ? const [] : inbox;

  @override
  Future<int> archivedCount() async => 3;

  @override
  Stream<String> get openRequests => const Stream.empty();

  @override
  Future<String?> takeLaunchConversation() async => null;

  @override
  Future<AppSettings> settings() async =>
      const AppSettings(unifiedNotifications: true);

  @override
  Future<void> setActiveConversation(String? key) async {}

  @override
  Future<void> setPinned(String key, bool value) async =>
      calls.add('pin:$key:$value');

  @override
  Future<void> setArchived(String key, bool value) async =>
      calls.add('archive:$key:$value');

  @override
  Future<void> markAllRead() async => calls.add('markAllRead');

  @override
  Future<List<SearchHit>> search(String query) async {
    searches.add(query);
    if (searchGate != null) await searchGate!.future;
    return [
      SearchHit(
        key: 'com.whatsapp|Ali',
        packageName: 'com.whatsapp',
        title: 'Ali',
        text: 'İstanbul’a vardım',
        time: DateTime(2026, 10, 9),
        sender: 'Ali',
      ),
    ];
  }

  @override
  Future<int> saveRule(Rule rule) async {
    saved.add(rule);
    return 1;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Web implements WebBridge {
  @override
  Stream<void> get changes => const Stream.empty();
  @override
  Future<List<WebService>> services() async => [];
  @override
  Future<List<InstalledApp>> apps() async {
    WebRegistry.customNames = {'example.market': 'OLX'};
    return [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('a burst of events waits for the last refresh', () async {
    final queue = ReloadQueue();
    final gate = Completer<void>();
    int running = 0, reads = 0;
    Future<void> read() async {
      expect(++running, 1);
      reads++;
      await gate.future;
      running--;
    }

    final pending = List.generate(30, (_) => queue.run(read));
    expect(reads, 1);
    gate.complete();
    await Future.wait(pending);
    expect(reads, 2);
    await queue.run(read);
    expect(reads, 3);
  });

  testWidgets('group and direct filters combine with the app', (t) async {
    final bridge = _FakeBridge();
    for (final pkg in ['com.whatsapp', 'com.discord']) {
      bridge.inbox.add(
        Conversation(
          key: pkg,
          packageName: pkg,
          title: 'Team $pkg',
          isGroup: true,
          lastText: 'hi',
          lastTime: DateTime(2026),
          unread: 0,
          canReply: false,
        ),
      );
    }
    await t.pumpWidget(MaterialApp(home: InboxScreen(bridge: bridge)));
    await t.pumpAndSettle();
    Future<void> select(String name) async {
      await t.tap(find.byTooltip('Sohbet türü'));
      await t.pumpAndSettle();
      await t.tapAt(t.getCenter(find.text(name)));
      await t.pumpAndSettle();
    }

    await select('Gruplar');
    expect(find.text('Ali'), findsNothing);
    expect(find.textContaining('Team '), findsNWidgets(2));
    await t.tap(find.byTooltip('WhatsApp'));
    await t.pumpAndSettle();
    expect(find.text('Team com.whatsapp'), findsOneWidget);
    expect(find.text('Team com.discord'), findsNothing);
    await select('Bire bir');
    expect(find.text('Ali'), findsOneWidget);
    expect(find.textContaining('Team '), findsNothing);
  });

  testWidgets('settings moves the entire bar and contains guided import', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({'tip_index': 99});
    final prefs = await LocalPrefs.load();
    final bridge = _FakeBridge();
    await t.pumpWidget(
      AppScope(
        prefs: prefs,
        authenticator: DeviceAuthenticator(),
        child: MaterialApp(home: InboxScreen(bridge: bridge)),
      ),
    );
    await t.pumpAndSettle();
    expect(t.getCenter(find.byTooltip('Diğer')).dy, lessThan(100));
    await t.tap(find.byTooltip('Diğer'));
    await t.pumpAndSettle();
    expect(find.text('Sohbetleri içe aktar'), findsNothing);
    await t.tap(find.text('Ayarlar'));
    await t.pumpAndSettle();
    for (final (category, option) in [
      ('Bildirimler', 'Birleşik bildirimler'),
      ('Bağlantılar', 'Telegram'),
      ('Gizlilik', 'Mesajları sakla'),
      ('Diğer', 'Ana ekran bileşeni'),
    ]) {
      await t.ensureVisible(find.text(category));
      await t.pumpAndSettle();
      await t.tap(find.text(category));
      await t.pumpAndSettle();
      expect(find.text(option), findsWidgets);
      await t.pageBack();
      await t.pumpAndSettle();
    }
    await t.ensureVisible(find.text('Yanıt bekleyenleri alta taşı'));
    await t.tap(find.text('Yanıt bekleyenleri alta taşı'));
    await t.pumpAndSettle();
    expect((await LocalPrefs.load()).waitingBottom, isTrue);
    await t.ensureVisible(find.text('Sohbet çubuğunu alta taşı'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sohbet çubuğunu alta taşı'));
    await t.pumpAndSettle();
    expect((await LocalPrefs.load()).bottomBar, isTrue);
    await t.tap(find.text('Sohbetleri içe aktar'));
    await t.pumpAndSettle();
    await t.tap(find.text('WhatsApp'));
    await t.pumpAndSettle();
    expect(find.textContaining('Medyasız'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.pageBack();
    await t.pumpAndSettle();
    for (final tooltip in ['Tüm mesajlarda ara', 'Sohbet türü', 'Diğer']) {
      expect(t.getCenter(find.byTooltip(tooltip)).dy, greaterThan(500));
    }
    expect(t.getCenter(find.byTooltip('WhatsApp')).dy, greaterThan(500));
  });

  testWidgets(
    'Compact header keeps search, app filters and menu on a narrow phone',
    (tester) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(() => WebRegistry.customNames = const {});
      final bridge = _FakeBridge();
      bridge.inbox.add(
        Conversation(
          key: 'local:example.market|Bike',
          packageName: 'example.market',
          title: 'Bike',
          isGroup: false,
          lastText: 'Hello',
          lastTime: DateTime(2026),
          unread: 0,
          canReply: false,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(bridge: bridge, web: _Web()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text('Mesajlar'), findsNothing);
      final more = find.byTooltip('Diğer');
      final search = find.byTooltip('Tüm mesajlarda ara');
      expect(tester.getCenter(search).dy, tester.getCenter(more).dy);
      expect(
        tester.getCenter(search).dx,
        lessThan(tester.getCenter(find.text('Tümü')).dx),
      );
      final tabs = find.byWidgetPredicate(
        (w) => w is ListView && w.scrollDirection == Axis.horizontal,
      );
      expect(find.byTooltip('WhatsApp'), findsOneWidget);
      await tester.drag(tabs.first, const Offset(-165, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('OLX'));
      await tester.pumpAndSettle();
      expect(find.text('Ali'), findsNothing);
      expect(find.text('Bike'), findsOneWidget);
      await tester.tap(search);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.enterText(find.byType(TextField), 'ist');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.textContaining('vardım'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(find.textContaining('vardım'), findsNothing);
      await tester.tapAt(const Offset(160, 500));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Ali'), findsNothing);
      await tester.tap(more);
      await tester.pumpAndSettle();
      for (final item in ['Kaydedilenler', 'Arşiv (3)', 'Ayarlar', 'Diğer']) {
        expect(find.text(item), findsOneWidget);
      }
      expect(find.text('İstatistikler'), findsNothing);
      await tester.tap(find.text('Diğer'));
      await tester.pumpAndSettle();
      for (final item in [
        'İstatistikler',
        'Servisler',
        'Kurallar',
        'Tümünü okundu say',
      ]) {
        expect(find.text(item), findsOneWidget);
      }
      await tester.tapAt(const Offset(4, 100));
      await tester.pumpAndSettle();
      await tester.drag(tabs.first, const Offset(165, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tümü'));
      await tester.pumpAndSettle();
      expect(find.text('Ali'), findsOneWidget);
    },
  );
  group('gelen kutusu', () {
    Future<_FakeBridge> pump(WidgetTester tester) async {
      final bridge = _FakeBridge();
      await tester.pumpWidget(MaterialApp(home: InboxScreen(bridge: bridge)));
      await tester.pumpAndSettle();
      return bridge;
    }

    testWidgets('uzun basınca sabitlenir', (tester) async {
      final bridge = await pump(tester);
      await tester.longPress(find.text('Ali'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sabitle'));
      await tester.pumpAndSettle();
      expect(bridge.calls, ['pin:com.whatsapp|Ali:true']);
    });

    testWidgets('uzun basınca arşivlenir', (tester) async {
      final bridge = await pump(tester);
      await tester.longPress(find.text('Ali'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Arşivle'));
      await tester.pumpAndSettle();
      expect(bridge.calls, ['archive:com.whatsapp|Ali:true']);
    });

    testWidgets('sabitli sohbette "Sabitlemeyi kaldır" çıkar', (tester) async {
      final bridge = _FakeBridge()..inbox = [_conversation(pinned: true)];
      await tester.pumpWidget(MaterialApp(home: InboxScreen(bridge: bridge)));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.push_pin_outlined), findsOneWidget);
      await tester.longPress(find.text('Ali'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sabitlemeyi kaldır'));
      await tester.pumpAndSettle();
      expect(bridge.calls, ['pin:com.whatsapp|Ali:false']);
    });

    testWidgets('menüden tümünü okundu say ve arşiv sayısı', (tester) async {
      final bridge = await pump(tester);
      await tester.tap(find.byTooltip('Diğer'));
      await tester.pumpAndSettle();
      expect(find.text('Arşiv (3)'), findsOneWidget);
      await tester.tap(find.text('Diğer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tümünü okundu say'));
      await tester.pumpAndSettle();
      expect(bridge.calls, ['markAllRead']);
    });
  });

  group('arama', () {
    testWidgets('clearing search discards an in-flight reply immediately', (
      tester,
    ) async {
      final gate = Completer<void>();
      final bridge = _FakeBridge()..searchGate = gate;
      await tester.pumpWidget(MaterialApp(home: SearchScreen(bridge: bridge)));
      await tester.enterText(find.byType(TextField), 'ist');
      await tester.pump(const Duration(milliseconds: 310));
      expect(bridge.searches, ['ist']);

      await tester.enterText(find.byType(TextField), '');
      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('vardım'), findsNothing);
    });

    testWidgets('yazmayı bekler, iki harften kısa sorguda aramaz', (
      tester,
    ) async {
      final bridge = _FakeBridge();
      await tester.pumpWidget(MaterialApp(home: SearchScreen(bridge: bridge)));
      await tester.enterText(find.byType(TextField), 'i');
      await tester.pump(const Duration(milliseconds: 400));
      expect(bridge.searches, isEmpty);

      await tester.enterText(find.byType(TextField), 'ist');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(find.byType(TextField), 'istanbul');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(bridge.searches, ['istanbul']);
      expect(find.textContaining('vardım'), findsOneWidget);
    });
  });

  group('kural zamanı', () {
    test('zaman özeti', () {
      const always = Rule(name: 'x', action: RuleAction.mute);
      expect(describeSchedule(always), isNull);
      const night = Rule(
        name: 'x',
        action: RuleAction.autoReply,
        activeFrom: 23 * 60,
        activeTo: 8 * 60,
        activeDays: 0x1f,
      );
      expect(describeSchedule(night), 'hafta içi 23:00–08:00');
      expect(
        describeSchedule(
          const Rule(name: 'x', action: RuleAction.mute, activeDays: 0x41),
        ),
        'Pzt, Paz',
      );
    });

    test('saat alanları harita dönüşümünde korunur', () {
      const r = Rule(
        name: 'x',
        action: RuleAction.mute,
        activeFrom: 60,
        activeTo: 120,
        activeDays: 0x60,
      );
      final back = Rule.fromMap({...r.toMap(), 'id': 1});
      expect(back.activeFrom, 60);
      expect(back.activeTo, 120);
      expect(back.activeDays, 0x60);
      expect(
        Rule.fromMap({...r.toMap(), 'id': 1}..remove('activeDays')).activeDays,
        Rule.allDays,
      );
    });

    testWidgets('düzenleyicide saat aralığı ve gün seçimi kaydedilir', (
      tester,
    ) async {
      final bridge = _FakeBridge();
      await tester.pumpWidget(
        MaterialApp(home: RuleEditScreen(bridge: bridge)),
      );
      await tester.tap(find.text('Sessize al'));
      await tester.pump();

      final timed = find.text('Yalnızca belirli saatlerde');
      await tester.ensureVisible(timed);
      await tester.pumpAndSettle();
      await tester.tap(timed);
      await tester.pumpAndSettle();
      expect(find.text('Başlangıç 23:00'), findsOneWidget);
      expect(find.textContaining('Gece yarısını aşar'), findsOneWidget);

      await tester.ensureVisible(find.text('Paz'));
      await tester.tap(find.text('Paz'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Kaydet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();

      final rule = bridge.saved.single;
      expect(rule.activeFrom, 23 * 60);
      expect(rule.activeTo, 8 * 60);
      expect(rule.activeDays, 0x3f); // pazar hariç
    });

    testWidgets('hiç gün seçilmezse kaydetmez', (tester) async {
      final bridge = _FakeBridge();
      await tester.pumpWidget(
        MaterialApp(home: RuleEditScreen(bridge: bridge)),
      );
      await tester.tap(find.text('Sessize al'));
      await tester.pump();
      for (final day in weekdayShort) {
        await tester.ensureVisible(find.text(day));
        await tester.tap(find.text(day));
        await tester.pump();
      }
      await tester.ensureVisible(find.text('Kaydet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();
      expect(bridge.saved, isEmpty);
      expect(find.text('En az bir gün seçin.'), findsOneWidget);
    });
  });
}
