import 'package:flutter/material.dart';
import '../core/apps.dart';
import '../core/device_inbox.dart';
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
  late DeviceInbox device;
  late Map<String, DeviceRow> sms;

  String subtitle(Conversation c) {
    final app = MessagingApp.of(c.packageName).name;
    final row = sms[c.key] ?? device.links[c.key];
    if (row == null) return app;
    return [app, if (!isDevice(c)) 'SMS', '${row["number"]}'].join(' · ');
  }

  // Never create a person with competing phone routes. A linked group can
  // still gain more app chats, or be unlinked first from Phone & SMS.
  bool compatible(InboxEntry entry) {
    if (selected.contains(entry)) return true;
    final members = [...selected, entry].expand((e) => e.members);
    final targets = {
      for (final c in members)
        if ((sms[c.key] ?? device.links[c.key])?['match'] case final String n)
          n,
    };
    if (targets.isEmpty) return true;
    return targets.length == 1 &&
        !members.any(
          (c) =>
              c.packageName == device.owner ||
              c.packageName == 'com.google.android.apps.messaging' ||
              c.packageName == 'com.samsung.android.messaging',
        );
  }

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
      device = await DeviceInbox.load(widget.bridge, all);
      sms = device.mergeableTexts;
      if (!mounted) return;
      final items = groupByPerson(
        all.where((c) => !c.isGroup && !c.archived).toList(),
      );
      for (final item in sms.entries) {
        items.add(InboxEntry.single(device.smsThread(item.key, item.value)));
      }
      items.sort((a, b) => b.latest.lastTime.compareTo(a.latest.lastTime));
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
        if (hint != null && compatible(hint)) selected.add(hint);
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
          subtitle(c),
          if (sms[c.key]?['match'] case final String n) n,
        ].any((v) => nameKey(v).contains(query)),
      );

  Future<void> review() async {
    if (saving || selected.length < 2) return;
    FocusScope.of(context).unfocus();
    final members = selected.expand((e) => e.members).toList();
    final apps = members.where((c) => !isDevice(c)).toList();
    if (apps.isEmpty) return;
    final thread = members.where(isDevice).firstOrNull;
    final row = sms[thread?.key];
    final savedName = device.names[row?['number']] as String?;
    final initial =
        members.map((m) => m.personName).whereType<String>().firstOrNull ??
        savedName ??
        (row == null
            ? personNameFor(members.first, selected.elementAt(1).latest)
            : apps.first.title);
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _ReviewMerge(
        initial: initial,
        members: members,
        subtitle: subtitle,
        rename: apps.length > 1,
      ),
    );
    if (!mounted || name == null) return;
    setState(() => saving = true);
    String? token;
    try {
      if (row != null) {
        // Recheck each app before linking. Never overwrite an existing
        // contact, even if its number disappeared while the picker was open.
        for (final app in apps) {
          if (await widget.bridge.phone('linked', {'key': app.key}) != null) {
            throw StateError('Phone route changed');
          }
        }
        token =
            await widget.bridge.phone('linkSms', {
                  'key': apps.first.key,
                  'match': row['match'],
                  'number': row['number'],
                })
                as String;
      }
      if (apps.length > 1) {
        await widget.bridge.mergePeople([
          for (final c in apps) c.key,
        ], name: name);
      }
    } catch (_) {
      if (token != null) {
        try {
          await widget.bridge.phone('unlink', {
            'key': apps.first.key,
            'smsToken': token,
          });
        } catch (_) {
          // A newer link may have replaced this one. Never remove that link.
        }
      }
      if (!mounted) return;
      setState(() {
        saving = false;
        failed = true;
      });
      return;
    }
    if (!mounted) return;
    apps.sort((a, b) => b.lastTime.compareTo(a.lastTime));
    Navigator.of(context).pop<ChatMerge>((name: name, members: apps));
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
                                final enabled = compatible(e);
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
                                    e.members.map(subtitle).toSet().join(' · '),
                                  ),
                                  enabled: enabled,
                                  selected: checked,
                                  trailing: fixed
                                      ? const Icon(
                                          Icons.lock_outline_rounded,
                                          size: 20,
                                        )
                                      : Icon(
                                          checked
                                              ? Icons.check_circle_outlined
                                              : Icons.circle_outlined,
                                          color: checked
                                              ? theme.colorScheme.onSurface
                                              : theme.colorScheme.outline,
                                        ),
                                  onTap: fixed || saving || !enabled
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
  const _ReviewMerge({
    required this.initial,
    required this.members,
    required this.subtitle,
    required this.rename,
  });
  final bool rename;
  final String Function(Conversation) subtitle;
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
        if (widget.rename)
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
            subtitle: Text(widget.subtitle(m)),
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
