import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mesaj_merkezi/core/bridge.dart';
import 'package:mesaj_merkezi/core/models.dart';
import 'package:mesaj_merkezi/screens/phone_screen.dart';
import 'package:mesaj_merkezi/l10n/l10n.dart';

final chat = Conversation(
  key: 'chat-1',
  packageName: 'com.whatsapp',
  title: 'Alex',
  isGroup: false,
  lastText: 'Hello',
  lastTime: DateTime(2026),
  unread: 0,
  canReply: true,
);

class Phones extends CoreBridge {
  final calls = <String>[];
  bool granted = true;
  bool contacts = true;
  bool lookupFails = false;
  String displayName = 'Alex';
  Map<String, Object?>? saved;
  final first = {'id': 1, 'token': 'A', 'number': '5550100', 'name': 'Alex'};
  final second = {'id': 2, 'token': 'B', 'number': '5550101', 'name': 'Alex'};
  @override
  Future<List<Conversation>> conversations({bool archived = false}) async => [
    chat,
  ];
  @override
  Future<List<Message>> messages(String key) async => [
    Message(
      id: 'a',
      text: 'Good morning',
      time: DateTime(2026),
      outgoing: false,
      sender: 'Alex',
    ),
  ];
  @override
  Future<Object?> phone(String method, [Map<String, Object?>? args]) async {
    calls.add(method);
    switch (method) {
      case 'status':
        return {
          'people': granted && contacts,
          'recent': granted,
          'texts': granted,
          'dialer': false,
        };
      case 'contactNames':
        if (lookupFails) throw StateError('unavailable');
        return {
          for (final n in args!['numbers'] as List<String>)
            if (n == '5550101') n: displayName,
        };
      case 'people':
        return [first, second];
      case 'recent':
        return [
          {'source': 'call', 'number': '5550101', 'type': 3, 'time': 4},
          {
            'source': 'call',
            'number': '5550101',
            'type': 2,
            'seconds': 65,
            'time': 2,
          },
        ].where((r) => args == null || r['number'] == args['number']).toList();
      case 'texts':
        return [
          {
            'source': 'SMS',
            'number': '5550100',
            'type': 1,
            'body': 'Private',
            'time': 2,
          },
          {
            'source': 'SMS',
            'number': '5550101',
            'type': 2,
            'body': 'See you',
            'time': 3,
          },
        ].where((r) => args == null || r['number'] == args['number']).toList();
      case 'linked':
        return saved;
      case 'validate':
        return args;
      case 'link':
        saved = second;
        return null;
      case 'unlink':
        saved = null;
        return null;
      case 'access':
        return false;
      case 'smsPlan':
        return {'subscription': 1, 'parts': 1};
      default:
        return null;
    }
  }
}

void main() {
  setUp(() => debugSetLanguage('en'));
  tearDown(() => debugSetLanguage('tr'));
  Future<void> start(
    WidgetTester t,
    Phones api, {
    bool link = false,
    bool sms = false,
  }) async {
    await t.pumpWidget(
      MaterialApp(
        home: PhoneScreen(
          bridge: api,
          chat: link ? chat : null,
          initial: sms ? {'number': '5550101', 'source': 'SMS'} : null,
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String label) async {
    if ([
      'Calls',
      'Messages',
      'Refresh',
      'Phone',
      'Unlink contact',
    ].contains(label)) {
      await t.tap(find.byIcon(Icons.more_vert_rounded));
      await t.pumpAndSettle();
    }
    await t.tap(find.text(label).first);
    await t.pumpAndSettle();
  }

  testWidgets('No permission prompts or provider reads on denied startup', (
    t,
  ) async {
    final api = Phones()..granted = false;
    await start(t, api);
    expect(api.calls, ['status']);
    await tap(t, 'Recents');
    await tap(t, 'Allow');
    expect(api.calls, isNot(contains('recent')));
    expect(api.calls, contains('access'));
  });
  testWidgets('Exact link joins only selected number and can be undone', (
    t,
  ) async {
    final api = Phones();
    await start(t, api, link: true);
    await tap(t, '5550101');
    expect(api.saved, isNull);
    await tap(t, 'Connect');
    expect(find.textContaining('Private'), findsNothing);
    expect(find.textContaining('Good morning'), findsOneWidget);
    expect(find.textContaining('See you'), findsOneWidget);
    expect(find.text('Missed call'), findsNothing);
    expect(api.calls, isNot(contains('recent')));
    api.calls.clear();
    await tap(t, 'Calls');
    expect(api.calls, isNot(contains('texts')));
    expect(find.text('Missed call'), findsOneWidget);
    expect(find.text('Outgoing call · 1:05'), findsOneWidget);
    expect(find.textContaining('Good morning'), findsNothing);
    expect(find.textContaining('See you'), findsNothing);
    await tap(t, 'Unlink contact');
    expect(api.saved, isNull);
    expect(find.text('Alex'), findsNWidgets(3));
  });
  testWidgets(
    'SMS opens a named message thread and refresh rechecks contacts',
    (t) async {
      final api = Phones();
      await start(t, api, sms: true);
      expect(find.text('SMS / MMS'), findsNothing);
      expect(find.text('Alex'), findsOneWidget);
      expect(find.text('5550101'), findsOneWidget);
      expect(find.text('See you'), findsOneWidget);
      expect(find.textContaining('Private'), findsNothing);
      expect(api.calls, isNot(contains('recent')));
      api.displayName = 'New name';
      await tap(t, 'Refresh');
      expect(find.text('New name'), findsOneWidget);
      api.contacts = false;
      api.calls.clear();
      await tap(t, 'Refresh');
      expect(find.text('New name'), findsNothing);
      expect(find.text('5550101'), findsOneWidget);
      expect(find.text('Show contact names'), findsOneWidget);
      expect(api.calls, isNot(contains('contactNames')));
      expect(api.calls, isNot(contains('access')));
      expect(find.text('See you'), findsOneWidget);
    },
  );

  testWidgets(
    'Recents opens calls without querying texts and returns to Recents',
    (t) async {
      final api = Phones();
      await start(t, api);
      await tap(t, 'Recents');
      expect(find.text('Alex'), findsNWidgets(2));
      await tap(t, 'Missed call');
      expect(find.text('Alex'), findsOneWidget);
      expect(find.text('Outgoing call · 1:05'), findsOneWidget);
      expect(find.text('See you'), findsNothing);
      expect(api.calls, isNot(contains('texts')));
      api.calls.clear();
      await tap(t, 'Messages');
      expect(api.calls, isNot(contains('recent')));
      expect(find.text('See you'), findsOneWidget);
      expect(find.text('Missed call'), findsNothing);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(find.text('Missed call'), findsOneWidget);
    },
  );

  testWidgets('A contacts provider failure leaves the SMS thread usable', (
    t,
  ) async {
    final api = Phones()..lookupFails = true;
    await start(t, api, sms: true);
    expect(find.text('5550101'), findsOneWidget);
    expect(find.text('See you'), findsOneWidget);
    expect(find.text('Alex'), findsNothing);
    expect(api.calls, isNot(contains('access')));
  });

  testWidgets(
    'Compact phone with larger text keeps both histories accessible',
    (t) async {
      t.view.physicalSize = const Size(320, 600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final api = Phones()..saved = Phones().second;
      await t.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: PhoneScreen(bridge: api, chat: chat),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('SMS/MMS'), findsOneWidget);
      await tap(t, 'Calls');
      expect(find.text('Missed call'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'An address book link is confirmed, then revalidated on later opens',
    (t) async {
      final api = Phones();
      final opened = <String>[];
      await t.pumpWidget(
        MaterialApp(
          home: PhoneScreen(
            bridge: api,
            openChat: (key) async {
              opened.add(key);
            },
            knownLinks: () => {if (api.saved != null) chat.key: api.saved!},
          ),
        ),
      );
      await t.pumpAndSettle();
      await tap(t, '5550101');
      await t.tap(find.byIcon(Icons.more_vert_rounded));
      await t.pumpAndSettle();
      await tap(t, 'Link contact');
      await tap(t, 'WhatsApp');
      expect(api.saved, isNull);
      await tap(t, 'Connect');
      expect(opened, [chat.key]);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      await tap(t, '5550101');
      expect(opened, [chat.key, chat.key]);
      expect(api.calls, isNot(contains('dial')));
      expect(api.calls, isNot(contains('send')));
    },
  );

  testWidgets('Opening a contact cannot dial or send without confirmation', (
    t,
  ) async {
    final api = Phones();
    await start(t, api);
    await tap(t, '5550101');
    await tap(t, 'Phone');
    expect(api.calls, isNot(contains('dial')));
    await tap(t, 'Open dialer');
    expect(api.calls.where((k) => k == 'dial'), hasLength(1));
    expect(find.text('SMS'), findsNothing);
    await t.enterText(find.byType(TextField), 'example');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('composer-send')));
    await t.pumpAndSettle();
    await tap(t, 'Cancel');
    expect(api.calls, isNot(contains('send')));
    expect(api.calls, isNot(contains('access')));
  });
}
