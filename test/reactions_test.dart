import 'package:flutter_test/flutter_test.dart';
import 'package:mesaj_merkezi/core/models.dart';
import 'package:mesaj_merkezi/core/reactions.dart';

Message row(int id, String text, {bool mine = false, bool deleted = false}) =>
    Message(
      id: '$id',
      text: text,
      sender: mine ? null : 'Bob',
      time: DateTime(2026, 1, 1, 10, id),
      outgoing: mine,
      deleted: deleted,
    );

void main() {
  test('English and Romanian, quotes and emoji clusters', () {
    final t = ReactionTimeline()
      ..addConversation([
        row(1, 'come here', mine: true),
        row(2, 'Bob reacted ❤️ to:come here'),
        row(3, 'Ada a reacționat cu 👍🏽 la „come here”'),
        row(4, 'Sam reacted with 👩‍💻 to “come here”'),
      ]);
    expect(t.messages.single.id, '1');
    expect(t.byTarget['1']!.values.map((r) => r.emoji), [
      '❤️',
      '👍🏽',
      '👩‍💻',
    ]);
  });
  test('sender fallback and replacement count each actor only once', () {
    final t = ReactionTimeline()
      ..addConversation([
        row(1, 'hi'),
        row(2, 'Reacted 👍 to: hi'),
        row(3, 'Bob reacted ❤️ to: hi'),
      ]);
    expect(t.byTarget['1']!.values.single.emoji, '❤️');
  });
  test(
    'no guess across conversations, duplicate quotes, deleted, partial, missing or outgoing',
    () {
      final t = ReactionTimeline()
        ..addConversation([row(1, 'hello')])
        ..addConversation([
          row(2, 'Reacted ❤️ to:hello'),
          row(3, 'yes'),
          row(4, 'yes'),
          row(5, 'Reacted ❤️ to: yes'),
          row(6, 'gone', deleted: true),
          row(7, 'Reacted ❤️ to: gone'),
          row(8, 'Hello…'),
          row(9, 'Reacted ❤️ to:Hello…'),
          row(10, 'hi'),
          row(11, 'Bob reacted hello to:hi'),
          row(12, 'Bob reacted ❤️ to:hi', mine: true),
        ]);
      expect(t.byTarget, isEmpty);
      expect(t.messages.length, 12);
    },
  );
}
