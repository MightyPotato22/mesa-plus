import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mesaj_merkezi/core/bridge.dart';
import 'package:mesaj_merkezi/core/models.dart';
import 'package:mesaj_merkezi/core/people.dart';
import 'package:mesaj_merkezi/core/settings.dart';
import 'package:mesaj_merkezi/screens/chat_screen.dart';
import 'package:mesaj_merkezi/screens/merge_chats_screen.dart';
import 'package:mesaj_merkezi/screens/inbox_screen.dart';
import 'package:mesaj_merkezi/ui/theme.dart';

Conversation _c(
  String key,
  String package,
  String title, {
  int minute = 0,
  int unread = 0,
  int? person,
  String? personName,
  bool pinned = false,
  bool group = false,
  bool canReply = false,
}) => Conversation(
  key: key,
  packageName: package,
  title: title,
  isGroup: group,
  lastText: 'son mesaj $key',
  lastTime: DateTime(2026, 10, 11, 12, minute),
  unread: unread,
  pinned: pinned,
  canReply: canReply,
  personId: person,
  personName: personName,
);

final _waYagiz = _c(
  'com.whatsapp|Yağız Arda',
  'com.whatsapp',
  'Yağız Arda',
  minute: 10,
  unread: 2,
  person: 7,
  personName: 'Yağız Arda',
  canReply: true,
);
final _igYagiz = _c(
  'com.instagram.android|yagiz.arda',
  'com.instagram.android',
  'yagiz.arda',
  minute: 30,
  unread: 1,
  person: 7,
  personName: 'Yağız Arda',
);
final _waAyse = _c(
  'com.whatsapp|Ayşe',
  'com.whatsapp',
  'Ayşe Kaya',
  minute: 20,
);

class _FakeBridge implements CoreBridge {
  List<Conversation> inbox = [];
  List<PersonSuggestion> suggestions = const [];
  final calls = <String>[];
  final Map<String, List<Message>> messagesByKey = {};

  @override
  Stream<String> changes = const Stream.empty();
  @override
  Stream<bool> get listenerStatusChanges => const Stream.empty();
  @override
  Stream<String> get openRequests => const Stream.empty();
  @override
  Future<ListenerStatus> listenerStatus() async =>
      const ListenerStatus(enabled: true, connected: true);
  @override
  Future<List<Conversation>> conversations({bool archived = false}) async =>
      archived ? const [] : inbox;
  @override
  Future<int> archivedCount() async => 0;
  @override
  Future<String?> takeLaunchConversation() async => null;
  @override
  Future<AppSettings> settings() async =>
      const AppSettings(unifiedNotifications: true);
  @override
  Future<List<PersonSuggestion>> personSuggestions() async => suggestions;
  @override
  Future<int> mergePeople(List<String> keys, {String? name}) async {
    calls.add('merge:${keys.join('+')}:$name');
    return 1;
  }

  @override
  Future<void> dismissPersonSuggestion(String a, String b) async {
    calls.add('dismiss:$a+$b');
    suggestions = const [];
  }

  // Sohbet ekranı.
  @override
  Future<List<Message>> messages(String key) async =>
      messagesByKey[key] ?? const [];
  @override
  Future<ReplyMode> replyMode(Conversation c) async =>
      c.canReply ? ReplyMode.direct : ReplyMode.app;
  @override
  Future<List<ScheduledMessage>> scheduledMessages({String? key}) async =>
      const [];
  @override
  Future<void> scheduleMessage(String key, String text, DateTime at) async =>
      calls.add('schedule:$key:$text');
  @override
  Future<void> markRead(String key) async => calls.add('read:$key');
  @override
  Future<void> setActiveConversation(String? key) async =>
      calls.add('active:$key');
  @override
  Future<void> setActiveConversations(List<String> keys) async =>
      calls.add('activeAll:${keys.length}');
  @override
  Future<void> sendReply(String key, String text, {bool auto = false}) async =>
      calls.add('reply:$key:$text');
  @override
  Future<bool> sendViaApp(Conversation c, String text) async {
    calls.add('viaApp:${c.key}:$text');
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final send = find.byKey(const ValueKey('composer-send'));
  final service = find.byKey(const ValueKey('composer-service'));
  Future<void> pick(WidgetTester t, String key, {bool hold = false}) async {
    if (hold) {
      await t.longPress(send);
    } else {
      await t.tap(service);
    }
    await t.pumpAndSettle();
    await t.tap(find.byKey(ValueKey('route-$key')));
    await t.pumpAndSettle();
  }

  group('kişiye göre toplama', () {
    test('aynı kişinin sohbetleri tek satır, sıra korunur', () {
      final entries = groupByPerson([_igYagiz, _waAyse, _waYagiz]);
      expect(entries, hasLength(2));
      final person = entries.first;
      expect(person.isPerson, isTrue);
      expect(person.summary.title, 'Yağız Arda');
      expect(person.summary.unread, 3);
      // En son yazışılan (Instagram) önce.
      expect(person.packages, ['com.instagram.android', 'com.whatsapp']);
      expect(person.summary.lastText, _igYagiz.lastText);
      expect(entries.last.summary.key, _waAyse.key);
    });

    test('tek üyesi görünen kişi normal sohbet olarak kalır', () {
      final entries = groupByPerson([_waYagiz, _waAyse]);
      expect(entries.every((e) => !e.isPerson), isTrue);
    });

    test('ad karşılaştırması Türkçe harf ve işaretlerden bağımsız', () {
      expect(nameKey('Yağız Arda'), nameKey('yagiz.arda'));
      expect(nameKey('İREM_ÇELİK'), 'iremcelik');
    });

    test('birleşen kişiye gerçek ada benzeyen başlık verilir', () {
      final ig = _c('ig|yagiz.arda', 'com.instagram.android', 'yagiz.arda');
      final wa = _c('wa|Yağız Arda', 'com.whatsapp', 'Yağız Arda');
      expect(personNameFor(ig, wa), 'Yağız Arda');
    });
  });

  group('gelen kutusu', () {
    Future<_FakeBridge> pumpInbox(
      WidgetTester tester,
      List<Conversation> inbox, {
      List<PersonSuggestion> suggestions = const [],
    }) async {
      final bridge = _FakeBridge()
        ..inbox = inbox
        ..suggestions = suggestions;
      await tester.pumpWidget(MaterialApp(home: InboxScreen(bridge: bridge)));
      await tester.pumpAndSettle();
      return bridge;
    }

    testWidgets('kişi tek satırda, toplam okunmamışla', (tester) async {
      await pumpInbox(tester, [_igYagiz, _waAyse, _waYagiz]);
      expect(find.text('Yağız Arda'), findsOneWidget);
      expect(find.text('yagiz.arda'), findsNothing);
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('"Aynı kişi mi?" önerisi birleştirilir', (tester) async {
      final ig = _c('ig|yagiz.arda', 'com.instagram.android', 'yagiz.arda');
      final wa = _c('wa|Yağız Arda', 'com.whatsapp', 'Yağız Arda');
      final bridge = await pumpInbox(
        tester,
        [ig, wa],
        suggestions: [PersonSuggestion(a: ig.key, b: wa.key, reason: 'name')],
      );
      expect(find.text('Aynı kişi mi?'), findsOneWidget);
      await tester.tap(find.text('Birleştir'));
      await tester.pumpAndSettle();
      expect(bridge.calls, contains('merge:${ig.key}+${wa.key}:Yağız Arda'));
    });

    testWidgets('"Farklı kişiler" öneriyi kaldırır', (tester) async {
      final ig = _c('ig|yagiz.arda', 'com.instagram.android', 'yagiz.arda');
      final wa = _c('wa|Yağız Arda', 'com.whatsapp', 'Yağız Arda');
      final bridge = await pumpInbox(
        tester,
        [ig, wa],
        suggestions: [PersonSuggestion(a: ig.key, b: wa.key, reason: 'name')],
      );
      await tester.tap(find.text('Farklı kişiler'));
      await tester.pumpAndSettle();
      expect(bridge.calls, contains('dismiss:${ig.key}+${wa.key}'));
      expect(find.text('Aynı kişi mi?'), findsNothing);
    });
  });

  group('merge chats', () {
    Future<void> tap(WidgetTester t, Finder finder) async {
      await t.tap(finder);
      await t.pumpAndSettle();
    }

    final wa = _c('wa', 'com.whatsapp', 'Alex Stone', canReply: true);
    final fb = _c(
      'fb',
      'com.facebook.orca',
      'Alex Stone',
      minute: 20,
      canReply: true,
    );
    final ig = _c('ig', 'com.instagram.android', 'alex.art', minute: 10);
    final team = _c('team', 'com.discord', 'Studio group', group: true);

    testWidgets(
      'inbox selects multiple apps across searches and requires review',
      (t) async {
        final bridge = _FakeBridge()..inbox = [fb, ig, wa, team];
        await t.pumpWidget(MaterialApp(home: InboxScreen(bridge: bridge)));
        await t.pumpAndSettle();
        await tap(t, find.byTooltip('Diğer'));
        await tap(t, find.text('Sohbetleri birleştir'));
        expect(find.text('Studio group'), findsNothing);
        await tap(t, find.byKey(const ValueKey('merge-fb')));
        await t.enterText(find.byType(TextField), 'instagram');
        await t.pumpAndSettle();
        expect(find.text('Alex Stone'), findsNothing);
        await tap(t, find.text('alex.art'));
        await tap(t, find.byTooltip('Temizle'));
        await tap(t, find.byKey(const ValueKey('merge-wa')));
        await tap(t, find.text('Devam (3)'));
        expect(bridge.calls.where((c) => c.startsWith('merge:')), isEmpty);
        await tap(t, find.text('Vazgeç'));
        expect(bridge.calls.where((c) => c.startsWith('merge:')), isEmpty);
        await tap(t, find.text('Devam (3)'));
        await t.enterText(find.byType(TextFormField), 'Lex');
        await t.pumpAndSettle();
        await tap(t, find.text('Birleştir'));
        expect(bridge.calls.where((c) => c.startsWith('merge:')), [
          'merge:fb+ig+wa:Lex',
        ]);
        expect(find.text('Sohbetleri birleştir'), findsNothing);
      },
    );

    testWidgets(
      'review SMS with WhatsApp and Messenger, no synthetic store keys',
      (t) async {
        final bridge = _SmsMergeBridge()..inbox = [fb, wa];
        await t.pumpWidget(
          MaterialApp(
            home: MergeChatsScreen(bridge: bridge, anchor: wa),
          ),
        );
        await t.pumpAndSettle();
        await tap(t, find.byKey(const ValueKey('merge-fb')));
        await t.enterText(find.byType(TextField), '5550143');
        await t.pumpAndSettle();
        await tap(t, find.text('SMS · +12025550143'));
        await tap(t, find.byTooltip('Temizle'));
        await tap(t, find.text('SMS · +12025550144'));
        await tap(t, find.text('Devam (3)'));
        expect(bridge.calls, isEmpty);
        expect(find.text('SMS · +12025550143'), findsAtLeastNWidgets(1));
        await tap(t, find.text('Birleştir'));
        expect(bridge.calls, [
          'link:wa:+12025550143',
          'merge:wa+fb:Alex Stone',
        ]);
      },
    );

    testWidgets(
      'SMS with one app links after confirmation without a database merge',
      (t) async {
        final bridge = _SmsMergeBridge()..inbox = [wa];
        await t.pumpWidget(MaterialApp(home: InboxScreen(bridge: bridge)));
        await t.pumpAndSettle();
        await t.longPress(find.text('Meet here'));
        await t.pumpAndSettle();
        await tap(t, find.byKey(const ValueKey('merge-wa')));
        await tap(t, find.text('Devam (2)'));
        await tap(t, find.text('Vazgeç'));
        expect(bridge.calls, isEmpty);
        await tap(t, find.text('Devam (2)'));
        await tap(t, find.text('Birleştir'));
        expect(bridge.calls, ['link:wa:+12025550143']);
      },
    );

    testWidgets(
      'failed membership check rolls back the newly made SMS link only',
      (t) async {
        final bridge = _SmsMergeBridge()
          ..inbox = [fb, wa]
          ..reject = true;
        await t.pumpWidget(
          MaterialApp(
            home: MergeChatsScreen(bridge: bridge, anchor: wa),
          ),
        );
        await t.pumpAndSettle();
        await tap(t, find.byKey(const ValueKey('merge-fb')));
        await tap(t, find.text('SMS · +12025550143'));
        await tap(t, find.text('Devam (3)'));
        await tap(t, find.text('Birleştir'));
        expect(bridge.calls, ['link:wa:+12025550143', 'undo:wa:token']);
      },
    );

    testWidgets('in-chat merge keeps the original draft and reply target', (
      t,
    ) async {
      final updates = StreamController<String>.broadcast();
      addTearDown(updates.close);
      final bridge = _FakeBridge()
        ..inbox = [fb, ig, wa]
        ..changes = updates.stream;
      for (final c in bridge.inbox) {
        bridge.messagesByKey[c.key] = [
          Message(
            id: c.key,
            text: 'From ${c.key}',
            time: c.lastTime,
            outgoing: false,
            sender: c.title,
          ),
        ];
      }
      await t.pumpWidget(
        MaterialApp(
          home: ChatScreen(bridge: bridge, conversation: wa),
        ),
      );
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'My draft');
      await tap(t, find.byTooltip('Diğer'));
      await tap(t, find.text('Sohbetleri birleştir'));
      await tap(t, find.byKey(const ValueKey('merge-fb')));
      await tap(t, find.byKey(const ValueKey('merge-ig')));
      await tap(t, find.text('Devam (3)'));
      await tap(t, find.text('Birleştir'));
      expect(find.byTooltip('Yanıt: WhatsApp'), findsOneWidget);
      expect(find.text('My draft'), findsOneWidget);
      for (final c in bridge.inbox) {
        expect(find.text('From ${c.key}'), findsOneWidget);
      }
      expect(bridge.calls, contains('activeAll:3'));
      bridge.messagesByKey[fb.key]!.add(
        Message(
          id: 'live',
          sender: fb.title,
          text: 'New from Messenger',
          time: DateTime(2026, 10, 12),
          outgoing: false,
        ),
      );
      updates.add(fb.key);
      await t.pumpAndSettle();
      expect(find.text('New from Messenger'), findsOneWidget);
      expect(find.byTooltip('Yanıt: WhatsApp'), findsOneWidget);
      await tap(t, send);
      expect(bridge.calls.where((c) => c.startsWith('reply:')), [
        'reply:wa:My draft',
      ]);
    });

    testWidgets('app filter preserves the most recent reply route', (t) async {
      final bridge = _FakeBridge()..inbox = [_igYagiz, _waYagiz];
      await t.pumpWidget(MaterialApp(home: InboxScreen(bridge: bridge)));
      await t.pumpAndSettle();
      await tap(t, find.text('WhatsApp').first);
      await tap(t, find.text('Yağız Arda'));
      expect(bridge.calls, contains('activeAll:2'));
      await t.enterText(find.byType(TextField), 'hello');
      await t.pumpAndSettle();
      await tap(t, send);
      expect(bridge.calls, contains('viaApp:${_igYagiz.key}:hello'));
    });

    testWidgets('long press an existing person to add a third route', (
      t,
    ) async {
      final bridge = _FakeBridge()..inbox = [_igYagiz, _waYagiz, fb];
      await t.pumpWidget(MaterialApp(home: InboxScreen(bridge: bridge)));
      await t.pumpAndSettle();
      await t.longPress(find.text('Yağız Arda'));
      await t.pumpAndSettle();
      await tap(t, find.text('Sohbetleri birleştir'));
      await tap(t, find.byKey(const ValueKey('merge-fb')));
      await tap(t, find.text('Devam (3)'));
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(ListTile),
        ),
        findsNWidgets(3),
      );
      await tap(t, find.text('Birleştir'));
      expect(
        bridge.calls,
        contains('merge:${_igYagiz.key}+${_waYagiz.key}+fb:Yağız Arda'),
      );
    });
  });

  group('kişi ekranı', () {
    Future<_FakeBridge> pumpPerson(WidgetTester tester) async {
      final bridge = _FakeBridge()
        ..messagesByKey[_waYagiz.key] = [
          Message(
            id: 'w1',
            sender: 'Yağız Arda',
            text: 'WhatsApp mesajı',
            time: DateTime(2026, 10, 11, 12, 10),
            outgoing: false,
          ),
        ]
        ..messagesByKey[_igYagiz.key] = [
          Message(
            id: 'i1',
            sender: 'yagiz.arda',
            text: 'Instagram mesajı',
            time: DateTime(2026, 10, 11, 12, 30),
            outgoing: false,
          ),
        ];
      await tester.pumpWidget(
        MaterialApp(
          home: ChatScreen(
            bridge: bridge,
            conversation: _igYagiz,
            members: [_igYagiz, _waYagiz],
          ),
        ),
      );
      await tester.pumpAndSettle();
      return bridge;
    }

    testWidgets('iki uygulamanın mesajları tek zaman çizgisinde', (
      tester,
    ) async {
      final bridge = await pumpPerson(tester);
      expect(find.text('Yağız Arda'), findsWidgets);
      expect(find.text('WhatsApp mesajı'), findsOneWidget);
      expect(find.text('Instagram mesajı'), findsOneWidget);
      // Eski mesaj ekranda yukarıda.
      expect(
        tester.getTopLeft(find.text('WhatsApp mesajı')).dy,
        lessThan(tester.getTopLeft(find.text('Instagram mesajı')).dy),
      );
      expect(bridge.calls, contains('read:${_waYagiz.key}'));
      expect(bridge.calls, contains('read:${_igYagiz.key}'));
      expect(bridge.calls, contains('activeAll:2'));
    });

    for (final direction in TextDirection.values) {
      testWidgets(
        'küçük ekranda aynı uygulama, iki hedef ve taslak ($direction)',
        (tester) async {
          tester.view.physicalSize = const Size(320, 680);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final bridge = _FakeBridge();
          final work = _c(
            'com.whatsapp|İş',
            'com.whatsapp',
            'İş',
            canReply: true,
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: direction == TextDirection.ltr
                  ? AppTheme.light()
                  : AppTheme.dark(),
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(320, 680),
                  textScaler: TextScaler.linear(1.5),
                ),
                child: Directionality(
                  textDirection: direction,
                  child: ChatScreen(
                    bridge: bridge,
                    conversation: _waYagiz,
                    members: [_waYagiz, work],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextField), 'Merhaba');
          await tester.pumpAndSettle();
          await pick(tester, work.key, hold: true);
          expect(find.byTooltip('Yanıt: WhatsApp · İş'), findsOneWidget);
          expect(find.textContaining('Yanıt:'), findsNothing);
          expect(find.text('Merhaba'), findsOneWidget);
          await tester.tap(send);
          await tester.pumpAndSettle();
          expect(bridge.calls.where((c) => c.startsWith('reply:')), [
            'reply:${work.key}:Merhaba',
          ]);
        },
      );
    }

    testWidgets(
      'new activity follows the source, preserving a manual choice and an active draft',
      (t) async {
        final changes = StreamController<String>.broadcast();
        addTearDown(changes.close);
        final bridge = _FakeBridge()..changes = changes.stream;
        await t.pumpWidget(
          MaterialApp(
            home: ChatScreen(
              bridge: bridge,
              conversation: _waYagiz,
              members: [_waYagiz, _igYagiz],
            ),
          ),
        );
        await t.pumpAndSettle();
        bool selected(String app) =>
            find.byTooltip('Yanıt: $app').evaluate().isNotEmpty;
        expect(selected('Instagram'), isTrue);
        Future<void> activity(Conversation c, int minute) async {
          bridge.messagesByKey[c.key] = [
            Message(
              id: '$minute',
              sender: 'Alex',
              text: 'Hi $minute',
              conversationKey: c.key,
              time: DateTime(2026, 10, 11, 12, minute),
              outgoing: false,
            ),
          ];
          changes.add(c.key);
          await t.pumpAndSettle();
        }

        await activity(_waYagiz, 31);
        expect(selected('WhatsApp'), isTrue);
        await pick(t, _igYagiz.key);
        await t.pumpAndSettle();
        await activity(_waYagiz, 31);
        expect(selected('Instagram'), isTrue);
        await t.enterText(find.byType(TextField), 'Keep me here');
        await activity(_waYagiz, 32);
        expect(selected('Instagram'), isTrue);
        expect(find.text('Keep me here'), findsOneWidget);
        await t.enterText(find.byType(TextField), '');
        await activity(_waYagiz, 33);
        expect(selected('WhatsApp'), isTrue);
      },
    );

    testWidgets(
      'SMS in a linked app chat uses a separate confirmed composer and never enters storage',
      (t) async {
        final bridge = _LinkedBridge();
        await t.pumpWidget(
          MaterialApp(
            home: ChatScreen(bridge: bridge, conversation: _waYagiz),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('From device'), findsOneWidget);
        expect(find.text('SMS/MMS'), findsOneWidget);
        expect(bridge.calls.where((v) => v.contains('device|')), isEmpty);
        await t.enterText(find.byType(TextField), 'SMS draft');
        await pick(t, _waYagiz.key, hold: true);
        await t.pumpAndSettle();
        expect(find.text('SMS draft'), findsNothing);
        await pick(t, 'device|+12025550143');
        await t.pumpAndSettle();
        expect(find.text('SMS draft'), findsOneWidget);
        expect(bridge.calls.where((v) => v.startsWith('reply:')), isEmpty);
      },
    );

    testWidgets(
      'Hold opens the chooser without sending and dismissing preserves the draft',
      (t) async {
        final bridge = await pumpPerson(t);
        expect(find.textContaining('Yanıt:'), findsNothing);
        expect(find.byType(ChoiceChip), findsNothing);
        await t.enterText(find.byType(TextField), 'Keep this draft');
        await t.pumpAndSettle();
        expect(
          (t.getCenter(send).dy - t.getCenter(service).dy).abs(),
          lessThan(1),
        );
        await t.longPress(send);
        await t.pumpAndSettle();
        expect(find.text('Yanıt:'), findsOneWidget);
        expect(find.text('Zamanla'), findsOneWidget);
        expect(find.byKey(ValueKey('route-${_waYagiz.key}')), findsOneWidget);
        await t.tapAt(const Offset(20, 25));
        await t.pumpAndSettle();
        expect(find.text('Keep this draft'), findsOneWidget);
        expect(find.byTooltip('Yanıt: Instagram'), findsOneWidget);
        expect(
          bridge.calls.where(
            (v) =>
                v.startsWith('reply:') ||
                v.startsWith('viaApp:') ||
                v.startsWith('schedule:'),
          ),
          isEmpty,
        );
        await pick(t, _waYagiz.key, hold: true);
        await t.longPress(send);
        await t.pumpAndSettle();
        await t.tap(find.text('Zamanla'));
        await t.pumpAndSettle();
        await t.tap(find.text('1 saat sonra'));
        await t.pumpAndSettle();
        expect(
          bridge.calls,
          contains('schedule:${_waYagiz.key}:Keep this draft'),
        );
      },
    );

    testWidgets(
      'A source-only service still provides a way back to a writable chat',
      (t) async {
        final source = _c(
          'local:archive',
          'com.discord',
          'Archive',
          minute: 40,
        );
        final bridge = _FakeBridge();
        await t.pumpWidget(
          MaterialApp(
            home: ChatScreen(
              bridge: bridge,
              conversation: source,
              members: [source, _waYagiz],
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(find.byType(TextField), findsNothing);
        await pick(t, _waYagiz.key);
        expect(find.byType(TextField), findsOneWidget);
        expect(find.byTooltip('Yanıt: WhatsApp'), findsOneWidget);
      },
    );

    testWidgets('yanıt seçilen uygulamadan gider', (tester) async {
      final bridge = await pumpPerson(tester);
      // Varsayılan: Instagram (yanıt yolu yok → uygulamada açılır).
      await tester.enterText(find.byType(TextField), 'Selam');
      await tester.pump();
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(bridge.calls, contains('viaApp:${_igYagiz.key}:Selam'));

      // WhatsApp seçilince doğrudan yanıt.
      await pick(tester, _waYagiz.key);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Naber');
      await tester.pump();
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(bridge.calls, contains('reply:${_waYagiz.key}:Naber'));
    });
  });
}

class _LinkedBridge extends _FakeBridge {
  @override
  Future<Object?> phone(String method, [Map<String, Object?>? args]) async =>
      switch (method) {
        'linked' => {
          'number': '+12025550143',
          'name': 'Alex',
          'token': 'one',
          'id': 7,
        },
        'status' => {'texts': true, 'people': true},
        'texts' => [
          {
            'id': 'sms-1',
            'number': '+12025550143',
            'time': DateTime(2026, 10, 11, 12, 45).millisecondsSinceEpoch,
            'source': 'SMS',
            'body': 'From device',
            'type': 1,
          },
        ],
        _ => null,
      };
}

class _SmsMergeBridge extends _FakeBridge {
  bool reject = false;
  @override
  Future<int> mergePeople(List<String> keys, {String? name}) async {
    if (reject) throw StateError('changed');
    return super.mergePeople(keys, name: name);
  }

  @override
  Future<Object?> phone(String method, [Map<String, Object?>? args]) async {
    switch (method) {
      case 'deviceInbox':
        return {
          'names': {'+12025550143': 'Alex Stone'},
          'texts': [
            for (final n in ['+12025550143', '+12025550144'])
              {
                'number': n,
                'match': n,
                'type': 1,
                'source': 'SMS',
                'body': n.endsWith('43') ? 'Meet here' : 'Other',
                'time': DateTime(2026, 10, 11, 13).millisecondsSinceEpoch,
              },
          ],
        };
      case 'linkSms':
        calls.add('link:${args!["key"]}:${args["number"]}');
        return 'token';
      case 'unlink':
        calls.add('undo:${args!["key"]}:${args["smsToken"]}');
    }
    return null;
  }
}
