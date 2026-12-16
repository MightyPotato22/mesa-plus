import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/bridge.dart';
import '../core/models.dart';
import '../core/whatsapp_export.dart';
import '../l10n/l10n.dart';

/// Dosyayı seçmek yazma izni vermez. Kaydetmeden önce kullanıcı tarih
/// düzenini, kendisini ve eklenecek satırları görür.
class HistoryImportScreen extends StatefulWidget {
  const HistoryImportScreen({
    super.key,
    required this.bridge,
    required this.chat,
  });
  final CoreBridge bridge;
  final Conversation chat;

  @override
  State<HistoryImportScreen> createState() => _HistoryImportState();
}

class _HistoryImportState extends State<HistoryImportScreen> {
  List<ExportPage> _pages = const [];
  ExportPage? _selected;
  String? _mine;
  int _boundary = 0;
  bool _busy = false;
  bool _saving = false;
  String? _error;

  Future<void> _pick() async {
    setState(() {
      _busy = true;
      _selected = null;
      _mine = null;
      _error = null;
      _pages = const [];
    });
    try {
      final raw = await widget.bridge.pickWhatsAppText();
      if (raw == null || !mounted) return;
      final pages = await compute(parseWhatsAppText, raw);
      if (!mounted) return;
      final boundary = await widget.bridge.historyBoundary(widget.chat.key);
      if (pages.isEmpty || boundary == null) throw const FormatException();
      _boundary = boundary;
      _pages = pages;
      _selected = pages.length == 1 ? pages.single : null;
    } catch (_) {
      _error = tr(
        'Dosya okunamadı. İki katılımcılı bir WhatsApp metin dosyası seçin.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _apply(List<ExportRow> rows) async {
    if (_mine == null || rows.isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      final count = await widget.bridge.importWhatsApp(widget.chat, _boundary, [
        for (final row in rows)
          {
            'time': row.time,
            'text': row.text,
            'sender': row.sender,
            'outgoing': row.sender == _mine,
          },
      ]);
      if (mounted) Navigator.pop(context, count);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = tr('İçe aktarılamadı. Dosyayı yeniden seçin.');
          _pages = const [];
          _selected = null;
          _saving = false;
        });
      }
    }
  }

  String _stamp(int time) {
    final date = DateTime.fromMillisecondsSinceEpoch(time);
    return '${MaterialLocalizations.of(context).formatMediumDate(date)} ${date.year} · ${TimeOfDay.fromDateTime(date).format(context)}';
  }

  @override
  Widget build(BuildContext context) {
    final page = _selected;
    final rows = page == null ? <ExportRow>[] : olderRows(page, _boundary);
    final theme = Theme.of(context);
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: Text(tr('WhatsApp geçmişini içe aktar'))),
        body: SafeArea(
          child: ListView.builder(
            padding: const EdgeInsets.all(20),
            itemCount: rows.length + 1,
            itemBuilder: (_, i) {
              if (i > 0) {
                final row = rows[i - 1];
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    row.text,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${row.sender == _mine ? tr('Siz') : row.sender} · ${_stamp(row.time)}',
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(widget.chat.title, style: theme.textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Text(
                    tr(
                      'Bu sohbeti WhatsApp’tan medyasız dışa aktarın. Yalnızca ilk kayıtlı dakikadan önceki metinler eklenir.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _busy || _saving ? null : _pick,
                    icon: const Icon(Icons.file_open_outlined),
                    label: Text(tr('Dosya seç')),
                  ),
                  Text(
                    '.txt  ·  UTF-8  ·  ≤ 2 MiB  ·  ≤ 5,000',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 16),
                  if (_busy || _saving) const LinearProgressIndicator(),
                  if (_error case final error?)
                    Text(
                      error,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  if (_pages.length == 2) ...[
                    Text(
                      tr('Tarih biçimi'),
                      style: theme.textTheme.titleMedium,
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final choice in _pages)
                          ChoiceChip(
                            label: Text(
                              choice.monthFirst ? 'MM/DD/YYYY' : 'DD/MM/YYYY',
                            ),
                            selected: page == choice,
                            onSelected: _saving
                                ? null
                                : (_) => setState(() => _selected = choice),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (page != null) ...[
                    if (rows.isNotEmpty) ...[
                      Text(
                        tr('Hangisi sizsiniz?'),
                        style: theme.textTheme.titleMedium,
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final name
                              in page.rows.map((row) => row.sender).toSet())
                            ChoiceChip(
                              label: Text(
                                name,
                                overflow: TextOverflow.ellipsis,
                              ),
                              selected: _mine == name,
                              onSelected: _saving
                                  ? null
                                  : (_) => setState(() => _mine = name),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],
                    Text(
                      tr('{added} eklenecek · {skipped} atlanacak', {
                        'added': rows.length,
                        'skipped':
                            page.omitted + page.rows.length - rows.length,
                      }),
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(tr('Sınır: {date}', {'date': _stamp(_boundary)})),
                    const SizedBox(height: 8),
                    const Divider(),
                  ],
                ],
              );
            },
          ),
        ),
        bottomNavigationBar: rows.isEmpty
            ? null
            : SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: FilledButton(
                  onPressed: _mine == null || _saving
                      ? null
                      : () => _apply(rows),
                  child: Text(tr('İçe aktar')),
                ),
              ),
      ),
    );
  }
}
