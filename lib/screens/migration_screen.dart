import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/apps.dart';
import '../core/bridge.dart';
import '../core/format.dart';
import '../core/migration.dart';
import '../core/models.dart';
import '../core/whatsapp_export.dart';
import '../l10n/l10n.dart';

class _Plan {
  _Plan(this.thread, this.page, this.mine, this.pkg, this.chat, this.boundary);
  final ImportThread thread;
  final ExportPage page;
  final String mine, pkg;
  final Conversation? chat;
  final int? boundary;
  String get title => chat?.title ?? thread.names.firstWhere((s) => s != mine);
  String get key => chat?.key ?? 'local:import:$pkg|$title';
  late final rows = boundary == null ? page.rows : olderRows(page, boundary!);
  String get summary => tr('{added} eklenecek · {skipped} atlanacak', {
    'added': rows.length,
    'skipped': page.omitted + page.rows.length - rows.length,
  });
  Map<String, Object?> encode() => {
    'key': key,
    'title': title,
    'package': pkg,
    'boundary': boundary,
    'rows': [
      for (final r in rows)
        {
          'text': r.text,
          'time': r.time,
          'sender': r.sender,
          'outgoing': r.sender == mine,
        },
    ],
  };
}

class MigrationScreen extends StatefulWidget {
  const MigrationScreen({super.key, required this.bridge});
  final CoreBridge bridge;
  @override
  State<MigrationScreen> createState() => _MigrationState();
}

class _MigrationState extends State<MigrationScreen> {
  ImportScan? scan;
  List<Conversation> targets = [];
  final plans = <ImportThread, _Plan>{};
  bool busy = false;
  String? error;
  String get title => tr('Sohbetleri içe aktar');
  String get readError => tr('Dosya okunamadı.');
  String get saveError => tr('İçe aktarılamadı. Dosyayı yeniden seçin.');

  Future<void> pick() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final files = await widget.bridge.pickExports();
      if (files == null || !mounted) return;
      final found = await compute(scanExports, files);
      if (!mounted) return;
      final all = [
        ...await widget.bridge.conversations(),
        ...await widget.bridge.conversations(archived: true),
      ];
      if (!mounted) return;
      scan = found;
      targets = all
          .where((c) => !c.isGroup && !c.key.startsWith('tg|'))
          .toList();
      plans.clear();
      if (found.chats.isEmpty) error = tr('Desteklenen sohbet bulunamadı.');
    } catch (_) {
      error = readError;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> review(ImportThread thread) async {
    final result = await Navigator.push<_Plan>(
      context,
      MaterialPageRoute(
        builder: (_) => _Review(
          bridge: widget.bridge,
          thread: thread,
          targets: targets,
          plan: plans[thread],
          taken: {
            for (final e in plans.entries)
              if (e.key != thread) e.value.key,
          },
        ),
      ),
    );
    if (mounted && result != null) {
      setState(() {
        plans.remove(thread);
        plans[thread] = result;
        error = null;
      });
    }
  }

  // Sadece aynı adı içeren, tek tarih düzenli, çakışmasız yeni arşivler.
  List<_Plan> suggestions(_Plan source) {
    final blocked = {
      for (final c in targets)
        if (c.packageName == source.pkg) c.title.trim().toLowerCase(),
      for (final p in plans.values)
        if (p.pkg == source.pkg) p.title.trim().toLowerCase(),
    };
    final options = <_Plan>[];
    for (final thread in scan!.chats) {
      if (thread.kind != source.thread.kind ||
          thread.pages.length != 1 ||
          !thread.names.contains(source.mine) ||
          plans.containsKey(thread)) {
        continue;
      }
      options.add(
        _Plan(thread, thread.pages.single, source.mine, source.pkg, null, null),
      );
    }
    final seen = <String>{};
    for (final p in options) {
      if (!seen.add(p.title.toLowerCase())) blocked.add(p.title.toLowerCase());
    }
    return options
        .where((p) => !blocked.contains(p.title.toLowerCase()))
        .toList();
  }

  Future<void> save() async {
    if (busy || plans.isEmpty) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final count = await widget.bridge.importBatch(
        plans.values.map((p) => p.encode()).toList(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('{count} mesaj içe aktarıldı.', {'count': count})),
        ),
      );
      Navigator.pop(context);
    } catch (_) {
      error = saveError;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = plans.values.fold(0, (n, p) => n + p.rows.length);
    final threads = scan?.chats ?? [];
    final last = plans.values.lastOrNull;
    final extra = last == null ? <_Plan>[] : suggestions(last);
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
            children: [
              if (threads.isEmpty) ...[
                Text(
                  tr(
                    'Bire bir sohbetleri seçin. Kaydetmeden önce her sohbeti inceleyin.',
                  ),
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 20),
                for (final item in [
                  (
                    'WhatsApp',
                    'TXT',
                    tr(
                      'Sohbeti açın → ⋮ → Diğer → Sohbeti dışa aktar → Medyasız. Dosyayı telefona kaydedin.',
                    ),
                  ),
                  (
                    'Messenger · Instagram',
                    'JSON',
                    tr(
                      'Hesaplar Merkezi → Bilgilerin ve izinlerin → Bilgilerini dışa aktar. Mesajları ve JSON biçimini seçin.',
                    ),
                  ),
                  (
                    'Telegram Desktop',
                    'JSON',
                    tr(
                      'Bilgisayarda sohbeti açın → ⋮ → Sohbet geçmişini dışa aktar → JSON. result.json dosyasını telefona kopyalayın.',
                    ),
                  ),
                ])
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsetsDirectional.only(
                      bottom: 16,
                      end: 12,
                    ),
                    expandedAlignment: AlignmentDirectional.centerStart,
                    title: Row(
                      children: [
                        Expanded(child: Text(item.$1)),
                        const SizedBox(width: 8),
                        Text(item.$2, style: theme.textTheme.labelLarge),
                      ],
                    ),
                    children: [Text(item.$3)],
                  ),
                const Divider(),
                Text(
                  tr(
                    'Yalnızca metin. Mevcut sohbetlerde ilk kayıtlı dakikadan önceki mesajlar eklenir.',
                  ),
                ),
                const SizedBox(height: 18),
              ],
              OutlinedButton.icon(
                onPressed: busy ? null : pick,
                icon: const Icon(Icons.folder_open_outlined),
                label: Text(tr('Dosyaları seç')),
              ),
              const SizedBox(height: 6),
              Text(
                'TXT · JSON · ZIP   /   ≤ 2 MiB × 30   /   ≤ 8 MiB',
                style: theme.textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              if (busy) const LinearProgressIndicator(),
              if (error != null)
                Text(error!, style: TextStyle(color: theme.colorScheme.error)),
              if ((scan?.rejected ?? 0) > 0)
                Text(tr('Atlanan: {count}', {'count': scan!.rejected})),
              if (threads.isNotEmpty) ...[
                Text(
                  tr('Hedefleri kontrol edin'),
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (last != null && extra.isNotEmpty)
                  TextButton.icon(
                    icon: const Icon(Icons.playlist_add),
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            for (final p in extra) {
                              plans[p.thread] = p;
                            }
                          }),
                    label: Text(
                      tr('{app} · {name} olarak {count} yeni sohbet ekle', {
                        'app': MessagingApp.of(last.pkg).name,
                        'name': last.mine,
                        'count': extra.length,
                      }),
                    ),
                  ),
                for (final thread in threads)
                  Builder(
                    builder: (_) {
                      final plan = plans[thread];
                      final provider = thread.kind == ExportKind.meta
                          ? 'Messenger / Instagram'
                          : MessagingApp.of(thread.kind.packages.first).name;
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          plan?.title ?? thread.names.join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          plan == null
                              ? '$provider · ${thread.pages.first.rows.length}'
                              : '${MessagingApp.of(plan.pkg).name} · ${plan.mine} · ${plan.summary}',
                        ),
                        leading: plan == null
                            ? const Icon(Icons.chat_bubble_outline)
                            : Icon(
                                Icons.check_circle_outline_rounded,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                        trailing: plan == null
                            ? const Icon(Icons.chevron_right)
                            : IconButton(
                                tooltip: tr('Kaldır'),
                                icon: const Icon(Icons.close),
                                onPressed: busy
                                    ? null
                                    : () =>
                                          setState(() => plans.remove(thread)),
                              ),
                        onTap: busy ? null : () => review(thread),
                      );
                    },
                  ),
              ],
            ],
          ),
        ),
        bottomNavigationBar: threads.isEmpty
            ? null
            : SafeArea(
                minimum: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (total > 10000) Text(tr('En fazla 10.000 mesaj.')),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: busy || total == 0 || total > 10000
                            ? null
                            : save,
                        child: Text('${tr("İçe aktar")} · $total'),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _Review extends StatefulWidget {
  const _Review({
    required this.bridge,
    required this.thread,
    required this.targets,
    required this.plan,
    required this.taken,
  });
  final CoreBridge bridge;
  final ImportThread thread;
  final List<Conversation> targets;
  final _Plan? plan;
  final Set<String> taken;
  @override
  State<_Review> createState() => _ReviewState();
}

class _ReviewState extends State<_Review> {
  ImportThread get thread => widget.thread;
  late String? mine = widget.plan?.mine;
  late String? pkg =
      widget.plan?.pkg ??
      (thread.kind == ExportKind.meta ? null : thread.kind.packages.first);
  late ExportPage? page =
      widget.plan?.page ??
      (thread.pages.length == 1 ? thread.pages.first : null);
  late _Plan? plan = widget.plan;
  bool loading = false, failed = false;
  String _stamp(int time) {
    final date = DateTime.fromMillisecondsSinceEpoch(time);
    return '${MaterialLocalizations.of(context).formatCompactDate(date)} · ${formatClock(date)}';
  }

  void change(VoidCallback fn) => setState(() {
    plan = null;
    failed = false;
    fn();
  });
  Future<void> destination(Conversation? c) async {
    setState(() {
      loading = true;
      failed = false;
      plan = null;
    });
    try {
      final cutoff = c == null
          ? null
          : await widget.bridge.historyBoundary(c.key);
      if (c != null && cutoff == null) throw const FormatException();
      plan = _Plan(thread, page!, mine!, pkg!, c, cutoff);
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final other = mine == null
        ? null
        : thread.names.firstWhere((s) => s != mine);
    final available = widget.targets
        .where((c) => c.packageName == pkg)
        .toList();
    final same = available
        .where((c) => c.title.trim().toLowerCase() == other?.toLowerCase())
        .toList();
    final choices = [...same, ...available.where((c) => !same.contains(c))];
    final p = plan;
    final conflict = p != null && widget.taken.contains(p.key);
    final preview = p?.rows ?? <ExportRow>[];
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 6),
      child: Text(text, style: theme.textTheme.titleMedium),
    );
    return Scaffold(
      appBar: AppBar(title: Text(tr('Hedefleri kontrol edin'))),
      body: SafeArea(
        child: ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          itemCount: preview.length + 1,
          itemBuilder: (_, index) {
            if (index > 0) {
              final row = preview[index - 1];
              return ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  row.text,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${row.sender == mine ? tr("Siz") : row.sender} · ${_stamp(row.time)}',
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    for (final app in thread.kind.packages)
                      ChoiceChip(
                        label: Text(MessagingApp.of(app).name),
                        selected: pkg == app,
                        onSelected: loading
                            ? null
                            : (_) => change(() => pkg = app),
                      ),
                  ],
                ),
                if (thread.pages.length > 1) ...[
                  heading(tr('Tarih biçimi')),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final option in thread.pages)
                        ChoiceChip(
                          label: Text(
                            option.monthFirst ? 'MM/DD/YYYY' : 'DD/MM/YYYY',
                          ),
                          selected: page == option,
                          onSelected: loading
                              ? null
                              : (_) => change(() => page = option),
                        ),
                    ],
                  ),
                ],
                heading(tr('Hangisi sizsiniz?')),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final name in thread.names)
                      ChoiceChip(
                        label: Text(name, overflow: TextOverflow.ellipsis),
                        selected: mine == name,
                        onSelected: loading
                            ? null
                            : (_) => change(() => mine = name),
                      ),
                  ],
                ),
                if (pkg != null && mine != null && page != null) ...[
                  heading(tr('Hedef sohbet')),
                  if (same.isEmpty)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.inventory_2_outlined),
                      title: Text(other!),
                      subtitle: Text(tr('Yeni, salt okunur sohbet')),
                      selected: p != null && p.chat == null,
                      onTap: loading ? null : () => destination(null),
                    ),
                  if (choices.isNotEmpty)
                    DropdownButton<Conversation>(
                      isExpanded: true,
                      hint: Text(tr('Mevcut sohbet')),
                      value: p?.chat,
                      items: [
                        for (final c in choices)
                          DropdownMenuItem(
                            value: c,
                            child: Text(
                              '${c.title} · ${formatListTime(c.lastTime, DateTime.now())} · ${c.lastText}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: loading ? null : destination,
                    ),
                  if (loading) const LinearProgressIndicator(),
                  if (failed) Text(tr('Erişim yok veya kayıt değişti.')),
                  if (p != null) ...[
                    heading(p.summary),
                    if (p.boundary != null)
                      Text(tr('Sınır: {date}', {'date': _stamp(p.boundary!)})),
                    if (conflict)
                      Text(
                        tr('Bu hedef zaten seçildi.'),
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    const Divider(),
                  ],
                ],
              ],
            );
          },
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(16),
        child: FilledButton(
          onPressed: preview.isEmpty || conflict
              ? null
              : () => Navigator.pop(context, p),
          child: Text(tr('Listeye ekle')),
        ),
      ),
    );
  }
}
