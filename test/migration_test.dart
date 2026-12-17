import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mesaj_merkezi/core/bridge.dart';
import 'package:mesaj_merkezi/core/models.dart';
import 'package:mesaj_merkezi/core/migration.dart';
import 'package:mesaj_merkezi/screens/migration_screen.dart';
import 'package:mesaj_merkezi/l10n/l10n.dart';

Uint8List wa(String name) =>
    utf8.encode('18/10/25, 09:00 - Me: hello\n18/10/25, 09:01 - $name: ok');
final meta = {
  'participants': [
    {'name': 'Me'},
    {'name': 'Jo'},
  ],
  'messages': [
    {'sender_name': 'Jo', 'timestamp_ms': 1640000001000, 'content': 'hi'},
    {'sender_name': 'Jo', 'timestamp_ms': 1640000001000, 'content': 'hi'},
    {'sender_name': 'Me', 'timestamp_ms': 1640000000000, 'content': 'cafÃ©'},
    {'sender_name': 'Jo', 'timestamp_ms': 1640000000000, 'photos': []},
  ],
};
final tg = {
  'type': 'personal_chat',
  'messages': [
    {
      'type': 'message',
      'from': 'Alex',
      'from_id': 'user42',
      'date_unixtime': '1660000000',
      'text': [
        'Good ',
        {'text': 'morning'},
      ],
    },
    {
      'type': 'message',
      'from': 'Me',
      'from_id': 'user21',
      'date_unixtime': '1660000001',
      'text': 'Hi',
    },
  ],
};
Uint8List data(Object v) => utf8.encode(jsonEncode(v));

class Fake extends CoreBridge {
  List<Map<String, Object?>>? sent;
  @override
  Future<List<Uint8List>> pickExports() async => [
    wa('Bob'),
    wa('Ada'),
    data(meta),
  ];
  @override
  Future<List<Conversation>> conversations({bool archived = false}) async => [];
  @override
  Future<int> importBatch(List<Map<String, Object?>> batch) async {
    sent = batch;
    return 4;
  }
}

void main() {
  test('Mixed files preserve Meta repeats and chronological ordering', () {
    final s = scanExports([
      wa('Bob'),
      data(meta),
      data(tg),
      Uint8List.fromList([255]),
      utf8.encode('{bad'),
    ]);
    expect(s.rejected, 2);
    expect(s.chats.map((c) => c.kind), [
      ExportKind.whatsapp,
      ExportKind.meta,
      ExportKind.telegram,
    ]);
    final m = s.chats[1].pages.single;
    expect(m.rows.map((r) => r.text), ['café', 'hi', 'hi']);
    expect(m.omitted, 1);
    final first = s.chats.last.pages.single.rows.first;
    expect(first.text, 'Good morning');
    expect(first.time, 1660000000000);
  });
  test('Telegram combined export filters groups, Meta checks participants', () {
    final s = scanExports([
      data({
        'chats': {
          'list': [
            tg,
            {'type': 'private_group'},
            tg,
          ],
        },
      }),
      data({
        ...meta,
        'participants': [
          {'name': 'Me'},
          {'name': 'Not Jo'},
        ],
      }),
      data({...meta, 'thread_type': 'RegularGroup'}),
      data({...tg, 'type': 'public_channel'}),
    ]);
    expect(s.rejected, 4);
    expect(s.chats.length, 2);
  });
  testWidgets('Only staged chats are written once after explicit import', (
    t,
  ) async {
    debugSetLanguage('en');
    addTearDown(() => debugSetLanguage('tr'));
    final api = Fake();
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => MigrationScreen(bridge: api),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String text) async {
      await t.tap(find.text(text).first);
      await t.pumpAndSettle();
    }

    await tap('open');
    await t.runAsync(() async {
      await t.tap(find.text('Choose files'));
      for (var i = 0; i < 80; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        if (t.binding.hasScheduledFrame) await t.pump();
        if (find.text('Me · Bob').evaluate().isNotEmpty) break;
      }
    });
    await t.pumpAndSettle();
    await tap('Me · Bob');
    await tap('Me');
    await tap('New read-only chat');
    await tap('Add to list');
    await tap('WhatsApp · Add 1 new chats as Me');
    expect(api.sent, isNull);
    await tap('Import · 4');
    expect(api.sent!.map((e) => e['title']), ['Bob', 'Ada']);
    expect((api.sent!.first['rows'] as List).map((e) => e['outgoing']), [
      true,
      false,
    ]);
  });
}
