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
  Map<String, Object?>? saved;
  final first = {'id': 1, 'token': 'A', 'number': '5550100', 'name': 'Alex'};
  final second = {'id': 2, 'token': 'B', 'number': '5550101', 'name': 'Alex'};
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
          'people': granted,
          'recent': granted,
          'texts': granted,
          'dialer': false,
        };
      case 'people':
        return [first, second];
      case 'recent':
        return [
          {'source': 'call', 'number': '5550101', 'type': 3, 'time': 4},
        ];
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
        ];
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
  Future<void> start(WidgetTester t, Phones api, {bool link = false}) async {
    await t.pumpWidget(
      MaterialApp(
        home: PhoneScreen(bridge: api, chat: link ? chat : null),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String label) async {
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
    expect(find.text('Missed call'), findsOneWidget);
    await tap(t, 'Unlink contact');
    expect(api.saved, isNull);
    expect(find.text('Alex'), findsNWidgets(3));
  });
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
    await tap(t, 'SMS');
    await t.enterText(find.byType(TextField), 'example');
    await tap(t, 'Send SMS');
    await tap(t, 'Cancel');
    expect(api.calls, isNot(contains('send')));
    expect(api.calls, isNot(contains('access')));
  });
}
