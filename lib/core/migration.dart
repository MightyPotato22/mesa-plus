import 'dart:convert';
import 'dart:typed_data';

import 'whatsapp_export.dart';

enum ExportKind {
  whatsapp(['com.whatsapp', 'com.whatsapp.w4b']),
  meta(['com.facebook.orca', 'com.instagram.android']),
  telegram(['org.telegram.messenger']);

  const ExportKind(this.packages);
  final List<String> packages;
}

class ImportThread {
  ImportThread(this.kind, this.pages);
  final ExportKind kind;
  final List<ExportPage> pages;
  late final List<String> names = pages.first.rows
      .map((r) => r.sender)
      .toSet()
      .toList();
}

typedef ImportScan = ({List<ImportThread> chats, int rejected});

/// Bazı Meta dosyalarında UTF-8 baytları Latin-1 olarak kaçırılmıştır.
String _metaText(String value) {
  if (!value.codeUnits.any((c) => c >= 194 && c <= 244)) return value;
  try {
    return utf8.decode(latin1.encode(value));
  } on ArgumentError {
    return value;
  } on FormatException {
    return value;
  }
}

String? _text(Object? value) {
  if (value is String) return value;
  if (value is! List) return null;
  final out = StringBuffer();
  for (final piece in value) {
    final text = piece is Map ? piece['text'] : piece;
    if (text is! String) return null;
    out.write(text);
  }
  return out.toString();
}

ImportThread? _jsonThread(Map data) {
  final telegram = data['type'] == 'personal_chat';
  final messages = data['messages'];
  if (messages is! List || messages.length > 10000) return null;
  final authors = <String>{};
  final identities = <String, String>{};
  if (!telegram) {
    final people = data['participants'];
    if (people is! List ||
        people.length != 2 ||
        data['thread_type'] == 'RegularGroup') {
      return null;
    }
    for (final person in people) {
      if (person is! Map || person['name'] is! String) return null;
      authors.add(_metaText(person['name']).trim());
    }
    if (authors.length != 2) return null;
  }
  final rows = <ExportRow>[];
  for (final message in messages) {
    if (message is! Map) return null;
    if (telegram && message['type'] != 'message' ||
        message['is_unsent'] == true) {
      continue;
    }
    final raw = message[telegram ? 'from' : 'sender_name'];
    final body = _text(message[telegram ? 'text' : 'content'])?.trim();
    if (body == null || body.isEmpty) continue;
    if (raw is! String || body.length > 32768) return null;
    final name = (telegram ? raw : _metaText(raw)).trim();
    if (name.isEmpty ||
        name.length > 128 ||
        name.contains(RegExp(r'[\x00-\x1f]'))) {
      return null;
    }
    int? time;
    if (telegram) {
      final id = message['from_id'];
      if (id is! String || !id.startsWith('user')) return null;
      if (identities.putIfAbsent(id, () => name) != name ||
          identities.length > 2) {
        return null;
      }
      final seconds = int.tryParse('${message['date_unixtime']}');
      if (seconds != null && seconds > 0 && seconds < 4102444800) {
        time = seconds * 1000;
      }
    } else {
      if (!authors.contains(name)) return null;
      if (message['timestamp_ms'] is int) time = message['timestamp_ms'];
    }
    if (time == null || time < 1104537600000 || time > 4102444800000) {
      return null;
    }
    rows.add((
      sender: name,
      time: time,
      text: telegram ? body : _metaText(body),
    ));
    if (rows.length > 5000) return null;
  }
  if (rows.map((r) => r.sender).toSet().length != 2) return null;
  // Meta en yeniyi önce verir. Eşit zaman damgalarında kaynak sırasını koru.
  final indexed = (telegram ? rows : rows.reversed).indexed.toList()
    ..sort((a, b) {
      final order = a.$2.time.compareTo(b.$2.time);
      return order == 0 ? a.$1.compareTo(b.$1) : order;
    });
  return ImportThread(telegram ? ExportKind.telegram : ExportKind.meta, [
    (
      rows: indexed.map((e) => e.$2).toList(),
      omitted: messages.length - rows.length,
      monthFirst: false,
    ),
  ]);
}

/// Belgeleri ayrı işle. Hatalı bir dosya diğer önizlemeleri engellemez.
ImportScan scanExports(List<Uint8List> files) {
  final chats = <ImportThread>[];
  int rejected = 0;
  void add(ImportThread? chat) {
    if (chat == null || chats.length >= 30) {
      rejected++;
      return;
    }
    chats.add(chat);
  }

  for (final bytes in files) {
    try {
      if (bytes.length > 2097152) throw const FormatException();
      final raw = utf8.decode(bytes).trimLeft();
      if (raw.startsWith('{')) {
        final data = jsonDecode(raw);
        if (data is! Map) throw const FormatException();
        final all = data['chats'];
        if (all is Map && all['list'] is List) {
          for (final item in all['list']) {
            add(
              item is Map && item['type'] == 'personal_chat'
                  ? _jsonThread(item)
                  : null,
            );
          }
        } else {
          add(_jsonThread(data));
        }
      } else {
        final pages = parseWhatsAppText(bytes);
        add(pages.isEmpty ? null : ImportThread(ExportKind.whatsapp, pages));
      }
    } on FormatException {
      rejected++;
    } on StackOverflowError {
      rejected++;
    }
  }
  return (chats: chats, rejected: rejected);
}
