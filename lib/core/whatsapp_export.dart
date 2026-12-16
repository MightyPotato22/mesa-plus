import 'dart:convert';
import 'dart:typed_data';

typedef ExportRow = ({int time, String sender, String text});
typedef ExportPage = ({List<ExportRow> rows, int omitted, bool monthFirst});

/// WhatsApp'ın metin dışa aktarımı. Tarihler cihazın yerel saat diliminde.
final _header = RegExp(
  r'^\[?(\d{1,4})[./-](\d{1,2})[./-](\d{2,4}),?\s+(\d{1,2}):(\d{2})(?::(\d{2}))?(?:[ \u202f\u00a0]*([ap]m))?(?:\]\s*|\s+-\s+)(.*)$',
  caseSensitive: false,
);
final _author = RegExp(r'^([^:\n]{1,128}): (.*)$');
final _markers = RegExp('[\u200e\u200f\ufeff]');
final _attachment = RegExp(
  r'^(?:<media omitted>|<fișier media omis>|(?:image|video|audio|sticker|document|gif|contact) omitted|<attached:.*>|.*\(file attached\))$',
  caseSensitive: false,
);

List<ExportPage> parseWhatsAppText(Uint8List bytes) {
  if (bytes.length > 2097152) return [];
  final raw = utf8.decode(bytes);
  if (raw.contains('\u0000')) return [];
  final lines = const LineSplitter().convert(raw);
  if (lines.length > 30000) return [];
  ExportPage? parse(bool monthFirst) {
    final rows = <ExportRow>[];
    var skipped = 0;
    var timestamp = 0;
    String? sender;
    final text = StringBuffer();
    void flush() {
      if (sender == null) return;
      final body = text.toString().trim();
      if (body.isEmpty || _attachment.hasMatch(body)) {
        skipped++;
      } else {
        rows.add((time: timestamp, sender: sender!, text: body));
      }
      text.clear();
      sender = null;
    }

    for (final input in lines) {
      final line = input.replaceAll(_markers, '');
      final h = _header.firstMatch(line);
      if (h == null) {
        if (sender != null) {
          text.write('\n$line');
          if (text.length > 32768) return null;
        } else if (line.trim().isNotEmpty) {
          skipped++;
        }
        continue;
      }
      flush();
      int numAt(int i) => int.parse(h[i]!);
      final iso = h[1]!.length == 4;
      final year = iso ? numAt(1) : numAt(3) + (h[3]!.length == 2 ? 2000 : 0);
      final month = iso || !monthFirst ? numAt(2) : numAt(1);
      final day = iso ? numAt(3) : numAt(monthFirst ? 2 : 1);
      var hour = numAt(4);
      final ap = h[7]?.toLowerCase();
      if (ap != null) {
        if (hour < 1 || hour > 12) return null;
        hour = hour % 12 + (ap == 'pm' ? 12 : 0);
      }
      final minute = numAt(5), second = h[6] == null ? 0 : numAt(6);
      final date = DateTime(year, month, day, hour, minute, second);
      if (year < 2009 ||
          year > 2100 ||
          date.year != year ||
          date.month != month ||
          date.day != day ||
          date.hour != hour ||
          date.minute != minute ||
          date.second != second) {
        return null;
      }
      if (date.millisecondsSinceEpoch < timestamp) return null;
      timestamp = date.millisecondsSinceEpoch;
      final who = _author.firstMatch(h[8]!);
      if (who == null || who[1]!.trim().isEmpty) {
        skipped++;
        continue;
      }
      sender = who[1]!.trim();
      text.write(who[2]!);
      if (text.length > 32768 || rows.length >= 5000) return null;
    }
    flush();
    if (rows.isEmpty || rows.map((r) => r.sender).toSet().length != 2) {
      return null;
    }
    return (rows: rows, omitted: skipped, monthFirst: monthFirst);
  }

  final dmy = parse(false);
  final mdy = parse(true);
  if (dmy != null &&
      mdy != null &&
      !dmy.rows.indexed.any((e) => e.$2.time != mdy.rows[e.$1].time)) {
    return [dmy];
  }
  return [?dmy, ?mdy];
}

List<ExportRow> olderRows(ExportPage page, int boundary) =>
    page.rows.takeWhile((r) => r.time < boundary).toList();
