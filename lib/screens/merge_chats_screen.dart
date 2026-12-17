import 'package:flutter/material.dart';
import '../core/apps.dart';
import '../core/bridge.dart';
import '../core/models.dart';
import '../core/people.dart';
import '../l10n/l10n.dart';
import '../ui/avatars.dart';

typedef ChatMerge = ({String name, List<Conversation> members});

Future<ChatMerge?> showMergeChats(
  BuildContext context,
  CoreBridge bridge, {
  Conversation? anchor,
  Conversation? suggestion,
}) => Navigator.of(context).push<ChatMerge>(
  MaterialPageRoute(
    builder: (_) => MergeChatsScreen(
      bridge: bridge,
      anchor: anchor,
      suggestion: suggestion,
    ),
  ),
);

/// Select whole existing people, then review each individual route before saving.
class MergeChatsScreen extends StatefulWidget {
  const MergeChatsScreen({
    super.key,
    required this.bridge,
    this.anchor,
    this.suggestion,
  });
  final CoreBridge bridge;
  final Conversation? anchor;
  final Conversation? suggestion;

  @override
  State<MergeChatsScreen> createState() => _MergeChatsState();
}

class _MergeChatsState extends State<MergeChatsScreen> {
  final search = TextEditingController();
  final selected = <InboxEntry>{};
  InboxEntry? locked;
  List<InboxEntry>? entries;
  bool failed = false, saving = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final all = await widget.bridge.conversations();
      if (!mounted) return;
      final items = groupByPerson(
        all.where((c) => !c.isGroup && !c.archived).toList(),
      );
      InboxEntry? find(Conversation? c) => c == null
          ? null
          : items
                .where((e) => e.members.any((m) => m.key == c.key))
                .firstOrNull;
      final origin = find(widget.anchor);
      if (widget.anchor != null && origin == null) {
        setState(() => failed = true);
        return;
      }
      final hint = find(widget.suggestion);
      if (origin != null) {
        final names = origin.members.map((c) => nameKey(c.title)).toSet();
        bool similar(InboxEntry e) =>
            e.members.any((c) => names.contains(nameKey(c.title)));
        items.remove(origin);
        final matches = items.where(similar).toList();
        items.removeWhere(similar);
        items.insertAll(0, [origin, ...matches]);
      }
      setState(() {
        entries = items;
        locked = origin;
        if (origin != null) selected.add(origin);
        if (hint != null) selected.add(hint);
      });
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  bool matches(InboxEntry entry, String query) =>
      query.isEmpty ||
      entry.members.any(
        (c) => [
          c.title,
          c.personName ?? '',
          MessagingApp.of(c.packageName).name,
        ].any((v) => nameKey(v).contains(query)),
      );

  Future<void> review() async {
    if (saving || selected.length < 2) return;
    FocusScope.of(context).unfocus();
    final members = selected.expand((e) => e.members).toList();
    final initial =
        members.map((m) => m.personName).whereType<String>().firstOrNull ??
        personNameFor(members.first, selected.elementAt(1).latest);
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _ReviewMerge(initial: initial, members: members),
    );
    if (!mounted || name == null) return;
    setState(() => saving = true);
    try {
      await widget.bridge.mergePeople([
        for (final c in members) c.key,
      ], name: name);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        saving = false;
        failed = true;
      });
      return;
    }
    if (!mounted) return;
    members.sort((a, b) => b.lastTime.compareTo(a.lastTime));
    Navigator.of(context).pop<ChatMerge>((name: name, members: members));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final query = nameKey(search.text);
    final rows = entries?.where((e) => matches(e, query)).toList();
    final count = selected.fold<int>(0, (n, e) => n + e.members.length);
    return PopScope(
      canPop: !saving,
      child: Scaffold(
        appBar: AppBar(title: Text(tr('Sohbetleri birleştir'))),
        body: SafeArea(
          child: failed
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      tr(
                        'Sohbetler değişti veya gizli. Arşivi ve ertelenen sohbetleri kontrol edip tekrar deneyin.',
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : rows == null
              ? const Center(child: CircularProgressIndicator())
              : entries!.length < 2
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      tr(
                        'Birleştirmek için gelen kutusunda en az iki ayrı bire bir sohbet olmalı.',
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : Column(
                  children: [
                    if (MediaQuery.viewInsetsOf(context).bottom == 0)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
                        child: Text(
                          tr(
                            'Aynı kişiye ait sohbetleri seçin. İstediğiniz zaman ayırabilirsiniz.',
                          ),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                      child: TextField(
                        controller: search,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search_rounded),
                          hintText: tr('Ad veya uygulama ara'),
                          isDense: true,
                          suffixIcon: search.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: tr('Temizle'),
                                  icon: const Icon(Icons.close),
                                  onPressed: () => setState(search.clear),
                                ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: rows.isEmpty
                          ? Center(child: Text(tr('Sonuç bulunamadı.')))
                          : ListView.builder(
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              itemCount: rows.length,
                              itemBuilder: (context, i) {
                                final e = rows[i];
                                final c = e.summary;
                                final checked = selected.contains(e);
                                final fixed = e == locked;
                                return ListTile(
                                  key: ValueKey('merge-${e.latest.key}'),
                                  leading: ConversationAvatar(
                                    title: c.title,
                                    packageName: c.packageName,
                                    avatarPath: c.avatarPath,
                                    size: 44,
                                    showAppBadge: !e.isPerson,
                                  ),
                                  title: Text(
                                    c.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    e.packages
                                        .map((p) => MessagingApp.of(p).name)
                                        .join(' · '),
                                  ),
                                  selected: checked,
                                  trailing: fixed
                                      ? const Icon(
                                          Icons.lock_outline_rounded,
                                          size: 20,
                                        )
                                      : Icon(
                                          checked
                                              ? Icons.check_circle_rounded
                                              : Icons.circle_outlined,
                                          color: checked
                                              ? theme.colorScheme.primary
                                              : theme.colorScheme.outline,
                                        ),
                                  onTap: fixed || saving
                                      ? null
                                      : () => setState(() {
                                          if (!selected.remove(e)) {
                                            selected.add(e);
                                          }
                                        }),
                                );
                              },
                            ),
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: selected.length < 2 || saving
                              ? null
                              : review,
                          child: saving
                              ? const SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text('${tr('Devam')} ($count)'),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _ReviewMerge extends StatefulWidget {
  const _ReviewMerge({required this.initial, required this.members});
  final String initial;
  final List<Conversation> members;
  @override
  State<_ReviewMerge> createState() => _ReviewMergeState();
}

class _ReviewMergeState extends State<_ReviewMerge> {
  late String name = widget.initial;
  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(tr('Sohbetleri birleştir')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextFormField(
          initialValue: name,
          decoration: InputDecoration(labelText: tr('Kişinin adı')),
          onChanged: (v) => setState(() => name = v.trim()),
        ),
        const SizedBox(height: 12),
        for (final m in widget.members)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: AppIcon(packageName: m.packageName, size: 24),
            title: Text(m.title),
            subtitle: Text(MessagingApp.of(m.packageName).name),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Vazgeç')),
      ),
      FilledButton(
        onPressed: name.trim().isEmpty
            ? null
            : () => Navigator.pop(context, name.trim()),
        child: Text(tr('Birleştir')),
      ),
    ],
  );
}
