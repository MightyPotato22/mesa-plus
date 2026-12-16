import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mesaj_merkezi/core/bridge.dart';
import 'package:mesaj_merkezi/core/models.dart';
import 'package:mesaj_merkezi/core/whatsapp_export.dart';
import 'package:mesaj_merkezi/screens/history_import_screen.dart';

const file = '''20.01.2025, 09:00 - Messages are encrypted.
20.01.2025, 09:01 - Ana: hello
second line
20.01.2025, 09:02 - Bob: hi
20.01.2025, 09:02 - Bob: hi
20.01.2025, 09:03 - Ana: <Media omitted>
20.01.2025, 09:05 - Ana: already here''';

class _Bridge implements CoreBridge {
  int writes = 0;
  List<Map<String, Object>> sent = [];
  @override
  Future<Uint8List?> pickWhatsAppText() async => utf8.encode(file);
  @override
  Future<int?> historyBoundary(String key) async =>
      DateTime(2025, 1, 20, 9, 5).millisecondsSinceEpoch;
  @override
  Future<int> importWhatsApp(
    Conversation chat,
    int boundary,
    List<Map<String, Object>> rows,
  ) async {
    writes++;
    sent = rows;
    return rows.length;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test('Romanian dates, multiline, repeats and conservative reimport', () {
    final parsed = parseWhatsAppText(utf8.encode(file)).single;
    expect(parsed.omitted, 2);
    expect(parsed.rows.first.text, 'hello\nsecond line');
    final rows = olderRows(
      parsed,
      DateTime(2025, 1, 20, 9, 5).millisecondsSinceEpoch,
    );
    expect(rows.length, 3);
    expect(rows.last.text, 'hi');
    expect(olderRows(parsed, rows.first.time), isEmpty);
  });
  test('iOS and ambiguous dates require a choice, including AM/PM', () {
    final options = parseWhatsAppText(
      utf8.encode(
        '[4/5/25, 12:00:00 AM] Bob: hey\n[4/5/25, 1:15:12\u202fPM] Ana: hi',
      ),
    );
    expect(options.length, 2);
    expect(
      options.first.rows.first.time,
      DateTime(2025, 5, 4).millisecondsSinceEpoch,
    );
    expect(
      options.last.rows.last.time,
      DateTime(2025, 4, 5, 13, 15, 12).millisecondsSinceEpoch,
    );
  });
  test(
    'malformed dates, group files and oversized data cannot be imported',
    () {
      expect(parseWhatsAppText(utf8.encode('not an export')), isEmpty);
      expect(
        parseWhatsAppText(utf8.encode(file.replaceAll('20.01.', '30.02.'))),
        isEmpty,
      );
      expect(
        parseWhatsAppText(utf8.encode('$file\n20.01.2025, 10:00 - Cal: hi')),
        isEmpty,
      );
      expect(parseWhatsAppText(Uint8List(2097153)), isEmpty);
    },
  );
  testWidgets('preview requires an explicit identity and confirmation', (
    tester,
  ) async {
    final bridge = _Bridge();
    final chat = Conversation(
      key: 'com.whatsapp|Bob',
      packageName: 'com.whatsapp',
      title: 'Bob',
      isGroup: false,
      lastText: 'already here',
      lastTime: DateTime(2025, 1, 20, 9, 5),
      unread: 0,
      canReply: true,
    );
    int? count;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                count = await Navigator.push<int>(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        HistoryImportScreen(bridge: bridge, chat: chat),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Dosya seç'));
      for (var i = 0; i < 80; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        if (tester.binding.hasScheduledFrame) {
          await tester.pump();
          if (find.byType(ChoiceChip).evaluate().isNotEmpty) break;
        }
      }
    });
    await tester.pumpAndSettle();
    expect(bridge.writes, 0);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await tester.tap(find.widgetWithText(ChoiceChip, 'Ana'));
    await tester.pumpAndSettle();
    expect(bridge.writes, 0);
    await tester.tap(find.text('İçe aktar'));
    await tester.pumpAndSettle();
    expect(count, 3);
    expect(bridge.writes, 1);
    expect(bridge.sent.map((r) => r['outgoing']), [true, false, false]);
  });
}
