import 'package:flutter/widgets.dart';

import 'models.dart';

typedef ChatReaction = ({String actor, String emoji, Message notice});

/// Bildirim kimliği hedef mesajı içermez. Sadece aynı sohbetin tek ve
/// eksiksiz eşleşmesini katla. Kayıtların kendisini değiştirme.
class ReactionTimeline {
  final messages = <Message>[];
  final byTarget = <String, Map<String, ChatReaction>>{};

  static final _notice = RegExp(
    r'^(?:(.{1,100}?)\s+)?(?:reacted(?:\s+with)?|a reac[țţt]ionat(?:\s+cu)?)\s+(\S{1,40})\s+(?:to|la)(?:\s*:\s*|\s+)(.+)$',
    caseSensitive: false,
    unicode: true,
  );
  // Unicode kipinde tek bir emoji kümesi; düz harf ve sayılar kabul edilmez.
  static final _emoji = RegExp(
    r'[\u2600-\u27bf\u2190-\u21ff\u20e3\u2300-\u23ff\u2b00-\u2bff\u{1f000}-\u{1faff}]',
    unicode: true,
  );
  static const _quotes = {
    '"': '"',
    '“': '”',
    '„': '”',
    '«': '»',
    '‘': '’',
    "'": "'",
  };

  static ({String actor, String emoji, String target})? _parse(Message m) {
    if (m.outgoing ||
        m.deleted ||
        m.mediaKind != null ||
        m.starred ||
        m.text.length > 4096 ||
        m.id.startsWith('chat-export-') ||
        m.id.startsWith('wa-export-')) {
      return null;
    }
    final match = _notice.firstMatch(m.text.trim());
    if (match == null) return null;
    final actor = (match[1] ?? m.sender ?? '').trim();
    final emoji = match[2]!;
    if (actor.isEmpty ||
        emoji.characters.length != 1 ||
        !_emoji.hasMatch(emoji)) {
      return null;
    }
    var target = match[3]!.trim();
    if (target.length >= 2 && _quotes[target[0]] == target[target.length - 1]) {
      target = target.substring(1, target.length - 1).trim();
    }
    if (target.isEmpty || target.endsWith('…') || target.endsWith('...')) {
      return null;
    }
    return (actor: actor, emoji: emoji, target: target);
  }

  /// Kişinin birleştirilmiş zaman çizgisinde bile kaynakları ayrı işle.
  void addConversation(List<Message> rows) {
    final earlier = <String, Message?>{};
    for (final m in rows) {
      final parsed = _parse(m);
      if (parsed != null) {
        final target = earlier[parsed.target];
        if (target != null &&
            !target.deleted &&
            !target.failed &&
            target.mediaKind == null &&
            !target.time.isAfter(m.time)) {
          (byTarget[target.id] ??= {})[parsed.actor] = (
            actor: parsed.actor,
            emoji: parsed.emoji,
            notice: m,
          );
          continue;
        }
      }
      messages.add(m);
      final text = m.text.trim();
      earlier[text] = earlier.containsKey(text) ? null : m;
    }
  }
}
