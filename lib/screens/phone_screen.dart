import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/apps.dart';
import '../core/bridge.dart';
import '../core/device_inbox.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/people.dart';
import '../l10n/l10n.dart';
import '../ui/avatars.dart';
import '../ui/theme.dart';
import '../ui/message_status.dart';
import 'sms_composer.dart';
import 'merge_chats_screen.dart';

class PhoneScreen extends StatefulWidget {
  const PhoneScreen({
    super.key,
    required this.bridge,
    this.chat,
    this.initial,
    this.members = const [],
    this.openChat,
    this.knownLinks,
    this.returnAfterLink = false,
  });
  final CoreBridge bridge;
  final Conversation? chat;
  final List<Conversation> members;
  final DeviceRow? initial;
  final bool returnAfterLink;
  final Future<void> Function(String key)? openChat;
  final Map<String, DeviceRow> Function()? knownLinks;
  @override
  State<PhoneScreen> createState() => _PhoneState();
}

class _PhoneState extends State<PhoneScreen> with WidgetsBindingObserver {
  final draft = TextEditingController();
  StreamSubscription<String>? changes;
  final search = TextEditingController();
  String section = 'people';
  String history = 'texts';
  DeviceRow access = {};
  List<DeviceRow> rows = [];
  DeviceRow? selected;
  bool loading = false, busy = false, stale = false, failed = false;
  int version = 0;
  CoreBridge get api => widget.bridge;
  Conversation? get chat => widget.chat;
  Map<String, Object?> get key => {'key': chat!.key};
  String get title => tr('Telefon ve SMS');
  String get unavailable => tr('Erişim yok veya kayıt değişti.');
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.initial case final row?) {
      selected = row;
      section = history = row['source'] == 'call' ? 'recent' : 'texts';
    }
    try {
      changes = api.changes
          .where(
            (k) =>
                k == deviceChanged ||
                k == chat?.key ||
                widget.members.any((c) => c.key == k),
          )
          .listen((_) {
            if (!busy) load();
          });
    } catch (_) {
      // Older hosts refresh on resume and manual refresh.
    }
    load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    changes?.cancel();
    draft.dispose();
    search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !busy) load();
  }

  // These names are labels only. The original number and explicit contact
  // token (if any) remain the only input to actions and history selection.
  Future<DeviceRow> _contactNames(Iterable<Object?> values) async {
    final numbers = values.whereType<String>().toSet();
    if (numbers.isEmpty) return {};
    try {
      return deviceRow(
        await api.phone('contactNames', {'numbers': numbers.toList()}),
      );
    } catch (_) {
      // Contacts can be unavailable even while SMS and call log access work.
      return {};
    }
  }

  Future<void> load() async {
    final current = ++version;
    final tab = section;
    final log = history;
    setState(() {
      loading = true;
      failed = false;
      if (selected == null) rows = [];
      stale = false;
    });
    try {
      final status = deviceRow(await api.phone('status'));
      final data = <DeviceRow>[];
      var target = selected;
      var invalid = false;
      if (chat != null) {
        target = null;
        if (status['people'] == true || status['texts'] == true) {
          try {
            final link = await api.phone('linked', key);
            if (link != null) target = deviceRow(link);
          } catch (_) {
            invalid = true;
          }
        }
      } else if (target?['token'] != null) {
        try {
          target = deviceRow(await api.phone('validate', target));
        } catch (_) {
          target = null;
          invalid = true;
        }
      } else if (target != null &&
          status[tab] != true &&
          widget.initial == null) {
        target = null;
      }
      if (target == null) {
        if (tab != 'texts' && status[tab] == true) {
          data.addAll(deviceRows(await api.phone(tab)));
        }
        if (tab != 'people' && status['people'] == true) {
          final names = await _contactNames(data.map((r) => r['number']));
          for (final r in data) {
            if (names[r['number']] case final String name) r['name'] = name;
          }
        }
      } else {
        final number = target['number'] as String?;
        if (target['token'] == null && number != null) {
          final names = status['people'] == true
              ? await _contactNames([number])
              : {};
          target = {
            'number': number,
            'name': names[number],
            'match': target['match'],
          };
        }
        if (status[log] == true) {
          if (number == null) {
            // Non-dialable senders and multi-recipient MMS have no safe reply route.
            final id = target['id'];
            final sender = target['label'] as String?;
            if (target['source'] == 'SMS' &&
                sender != null &&
                sender.trim().isNotEmpty) {
              data.addAll(deviceRows(await api.phone(log, {'sender': sender})));
            } else {
              data.addAll(
                deviceRows(await api.phone(log)).where((r) => r['id'] == id),
              );
            }
          } else {
            data.addAll(deviceRows(await api.phone(log, {'number': number})));
          }
        }
        if (log == 'texts' && chat != null && target['token'] != null) {
          final owners = {
            'com.google.android.apps.messaging',
            'com.samsung.android.messaging',
            await api.phone('smsOwner'),
          };
          for (final app in widget.members.isEmpty ? [chat!] : widget.members) {
            if (status['texts'] == true && owners.contains(app.packageName)) {
              continue;
            }
            for (final m in await api.messages(app.key)) {
              if (!m.deleted) {
                data.add({
                  'time': m.time.millisecondsSinceEpoch,
                  'source': MessagingApp.of(app.packageName).name,
                  'type': m.outgoing ? 2 : 1,
                  'body': m.text,
                  'app': true,
                  'state': m.sendState,
                  'read': m.read,
                  'delivered': m.delivered,
                  'handoff': m.handoff,
                });
              }
            }
          }
        }
        data.sort((a, b) => (b['time'] as int).compareTo(a['time'] as int));
      }
      if (!mounted || current != version) return;
      setState(() {
        access = status;
        if (selected?['number'] != target?['number']) draft.clear();
        selected = target;
        rows = data;
        stale = invalid;
      });
    } catch (_) {
      if (mounted && current == version) {
        setState(() {
          failed = true;
          rows = [];
          access = {};
        });
      }
    } finally {
      if (mounted && current == version) setState(() => loading = false);
    }
  }

  void notice(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy || loading) return;
    setState(() => busy = true);
    try {
      await task();
    } catch (_) {
      notice(unavailable);
    } finally {
      if (mounted) {
        setState(() => busy = false);
        if (ModalRoute.of(context)?.isCurrent ?? true) await load();
      }
    }
  }

  Future<bool> allow(String id) async {
    final granted =
        access[id] == true ||
        await api.phone('access', {'section': id}) == true;
    if (!granted) notice(unavailable);
    return granted && mounted;
  }

  Future<bool> confirm(String heading, String detail, String yes) async {
    if (!mounted) return false;
    return await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text(heading),
                content: SingleChildScrollView(child: Text(detail)),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text(tr('Vazgeç')),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(yes),
                  ),
                ],
              ),
            ) ==
            true &&
        mounted;
  }

  Future<bool> openLinked(DeviceRow person) async {
    if (widget.openChat == null || person['token'] == null) return false;
    bool same(DeviceRow row) =>
        row['token'] == person['token'] ||
        (row['id'] == null &&
            person['match'] != null &&
            row['match'] == person['match'] &&
            row['name'] == person['name']);
    final matching = widget.knownLinks?.call().entries.where(
      (e) => same(e.value),
    );
    if (matching == null || matching.length != 1) return false;
    final key = matching.single.key;
    final current = await api.phone('linked', {'key': key});
    if (current == null || !mounted || !same(deviceRow(current))) {
      return false;
    }
    await widget.openChat!(key);
    return true;
  }

  /// Pick a real chat from a saved contact. Never infer one from a name.
  Future<void> connect(DeviceRow person) async {
    if (await openLinked(person) || !mounted) return;
    final apps = await api.conversations();
    if (!mounted) return;
    final known = widget.knownLinks?.call() ?? const {};
    final groups = groupByPerson(apps)
        .where(
          (e) =>
              !e.latest.isGroup &&
              !e.members.any((m) => known.containsKey(m.key)),
        )
        .toList();
    var query = '';
    final chosen = await showModalBottomSheet<InboxEntry>(
      isScrollControlled: true,
      useSafeArea: true,
      context: context,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: FractionallySizedBox(
          heightFactor: .82,
          child: StatefulBuilder(
            builder: (ctx, update) {
              final visible = groups
                  .where(
                    (e) => [
                      e.summary.title,
                      for (final m in e.members) m.title,
                      for (final p in e.packages) MessagingApp.of(p).name,
                    ].any((v) => v.toLowerCase().contains(query)),
                  )
                  .toList();
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: TextField(
                      onChanged: (v) =>
                          update(() => query = v.trim().toLowerCase()),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: tr('Ara'),
                      ),
                    ),
                  ),
                  if (visible.isEmpty) Text(tr('Kayıt yok')),
                  Expanded(
                    child: ListView.builder(
                      itemCount: visible.length,
                      itemBuilder: (_, i) {
                        final item = visible[i];
                        return ListTile(
                          title: Text(item.summary.title),
                          subtitle: Text(
                            item.packages
                                .map((p) => MessagingApp.of(p).name)
                                .join(' · '),
                          ),
                          onTap: () => Navigator.pop(ctx, item),
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    if (chosen == null ||
        !await confirm(
          tr('Kişiyi bağla'),
          '${chosen.summary.title}\n↔\n${person["name"]}\n${person["number"]}',
          tr('Bağla'),
        )) {
      return;
    }
    for (final m in chosen.members) {
      if (await api.phone('linked', {'key': m.key}) != null) {
        notice(unavailable);
        return;
      }
    }
    await api.phone('link', {'key': chosen.latest.key, ...person});
    if (mounted) await widget.openChat!(chosen.latest.key);
  }

  Future<void> choose(DeviceRow record) async {
    if (record['number'] == null) return;
    final person = record['token'] != null
        ? record
        : <String, Object?>{'number': record['number']};
    if (chat == null && await openLinked(person)) return;
    if (chat != null) {
      if (!await confirm(
        tr('Kişiyi bağla'),
        '${chat!.title}\n↔\n${person["name"]}\n${person["number"]}',
        tr('Bağla'),
      )) {
        return;
      }
      await api.phone('link', {...key, ...person});
      if (mounted && widget.returnAfterLink && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
        return;
      }
    }
    search.clear();
    history = section == 'recent' ? 'recent' : 'texts';
    draft.clear();
    rows = [];
    selected = person;
  }

  Future<void> call(DeviceRow person) async {
    final direct = access['dialer'] == true;
    if (direct && !await allow('call')) return;
    List<DeviceRow> routes = [];
    if (direct && access['accounts'] == true) {
      routes = deviceRows(await api.phone('routes', person));
    }
    if (!mounted) return;
    final route = await showModalBottomSheet<DeviceRow>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(
                '${person["number"]}',
                textDirection: TextDirection.ltr,
              ),
              subtitle: Text(person['name'] as String? ?? title),
            ),
            for (final option in [...routes, <String, Object?>{}])
              ListTile(
                leading: Icon(
                  option['preferred'] == true
                      ? Icons.star_outline_rounded
                      : Icons.call_outlined,
                ),
                title: Text(
                  option['name'] as String? ??
                      (direct ? tr('Şimdi ara') : tr('Telefonda aç')),
                ),
                subtitle: option.isEmpty ? null : Text(tr('Şimdi ara')),
                onTap: () => Navigator.pop(ctx, option),
              ),
          ],
        ),
      ),
    );
    if (route != null && mounted) {
      await api.phone('dial', {...person, ...route, 'direct': direct});
    }
  }

  Future<void> prefer(DeviceRow person) async {
    if (!await allow('accounts')) return;
    final routes = deviceRows(await api.phone('routes', person));
    if (!mounted) return;
    if (routes.isEmpty) {
      notice(unavailable);
      return;
    }
    final option = await showModalBottomSheet<DeviceRow>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final r in routes)
              ListTile(
                leading: Icon(
                  r['preferred'] == true
                      ? Icons.star_outline_rounded
                      : Icons.sim_card_outlined,
                ),
                title: Text('${r["name"]}'),
                onTap: () => Navigator.pop(ctx, r),
              ),
            ListTile(
              title: Text(tr('Temizle')),
              onTap: () => Navigator.pop(ctx, <DeviceRow>{}),
            ),
          ],
        ),
      ),
    );
    if (option != null) await api.phone('prefer', {...person, ...option});
  }

  Future<void> role() async {
    if (access['dialer'] == true) {
      await api.phone('defaults');
      return;
    }
    if (!await confirm(
      tr('Varsayılan telefon'),
      tr(
        'Deneysel. Gelen aramalar ve kilit ekranı cihazda doğrulanmadı. Yalnızca test telefonunda kullanın.',
      ),
      tr('Devam'),
    )) {
      return;
    }
    if (!await allow('alerts')) return;
    await api.phone('role');
  }

  Widget entry(DeviceRow r) {
    final contact = r['token'] != null;
    final source = r['source'];
    final isCall = source == 'call' && r['app'] != true;
    final kind = r['type'];
    final missed = isCall && kind == 3;
    final date = contact
        ? null
        : DateTime.fromMillisecondsSinceEpoch(r['time'] as int);
    final name = r['name'] ?? r['label'] ?? r['number'] ?? '—';
    final seconds = r['seconds'] as int? ?? 0;
    final duration = seconds > 0
        ? ' · ${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}'
        : '';
    final direction = switch (kind) {
      1 => '↙',
      2 => '↗',
      3 => '↙',
      5 => '×',
      _ => '·',
    };
    final info = contact
        ? '${r["number"]}'
        : isCall
        ? '${callLabel(kind)}$duration'
        : '$direction $source · ${r["body"] ?? ""}';
    void open() {
      if (selected == null && r['number'] != null) {
        run(() => choose(r));
        return;
      }
      if (contact) return;
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(formatWhen(date!, DateTime.now())),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (r['photo'] != null)
                  FutureBuilder<Object?>(
                    future: api.phone('photo', {
                      'part': r['photo'],
                      'message': r['id'],
                    }),
                    builder: (_, snapshot) => snapshot.hasData
                        ? Image.memory(
                            snapshot.data! as Uint8List,
                            excludeFromSemantics: true,
                          )
                        : snapshot.hasError
                        ? Text(unavailable)
                        : const LinearProgressIndicator(),
                  ),
                SelectableText(info),
              ],
            ),
          ),
        ),
      );
    }

    if (selected != null && !isCall) {
      final theme = Theme.of(context);
      final mine = kind == 2 || kind == 4 || kind == 5 || kind == 6;
      final colors = theme.colorScheme;
      final foreground = mine ? Colors.white : colors.onSurface;
      final state = r['state'] as String? ?? deviceSendState(r);
      return Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: .94,
          child: Align(
            alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
              child: Material(
                color: mine
                    ? AppTheme.outgoing(theme.brightness)
                    : colors.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(21),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: open,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 2,
                      alignment: mine ? WrapAlignment.end : WrapAlignment.start,
                      crossAxisAlignment: WrapCrossAlignment.end,
                      children: [
                        Text(
                          '${r["body"] ?? ""}',
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: foreground,
                          ),
                        ),
                        if (mine || r['app'] == true || source == 'MMS')
                          Wrap(
                            spacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (r['app'] == true ||
                                  source == 'MMS' ||
                                  state == 'failed')
                                Text(
                                  state == 'failed'
                                      ? tr('Gönderilemedi.')
                                      : '$source',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: foreground.withValues(alpha: .85),
                                  ),
                                ),
                              if (mine)
                                MessageStatus(
                                  foreground: foreground,
                                  state: state,
                                  read: r['read'] == true,
                                  delivered:
                                      r['delivered'] == true || smsDelivered(r),
                                  handoff: r['handoff'] == true,
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return ListTile(
      leading: contact
          ? InitialsAvatar(title: '$name', size: 40)
          : Icon(
              isCall
                  ? (missed
                        ? Icons.call_missed_rounded
                        : kind == 2
                        ? Icons.call_made
                        : Icons.call_received)
                  : r['app'] == true
                  ? Icons.chat_bubble_outline
                  : Icons.sms_outlined,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
      title: Text(
        selected == null ? '$name' : info,
        maxLines: selected == null ? 1 : 6,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: selected == null
          ? Text(info, maxLines: 2, overflow: TextOverflow.ellipsis)
          : Text(formatWhen(date!, DateTime.now())),
      trailing: date == null || selected != null
          ? null
          : Text(
              formatListTime(date, DateTime.now()),
              style: Theme.of(context).textTheme.labelSmall,
            ),
      onTap: open,
    );
  }

  Widget historyView(DeviceRow person) {
    final messages = history == 'texts';
    final allowed = access[history] == true;
    final now = DateTime.now();
    DateTime timeAt(int i) =>
        DateTime.fromMillisecondsSinceEpoch(rows[i]['time'] as int);
    return Column(
      children: [
        if (loading && rows.isEmpty) const LinearProgressIndicator(),
        if (failed || stale) Text(unavailable),
        if (access['people'] != true && person['number'] != null)
          TextButton.icon(
            icon: const Icon(Icons.contacts_outlined),
            label: Text(tr('Kişi adlarını göster')),
            onPressed: () => run(() async {
              await allow('people');
            }),
          ),
        Expanded(
          child: ListView.builder(
            key: ValueKey(history),
            reverse: messages,
            padding: const EdgeInsets.symmetric(vertical: 12),
            itemCount: rows.length + ((!allowed || rows.isEmpty) ? 1 : 0),
            itemBuilder: (context, index) {
              if (index == rows.length) {
                if (!allowed) {
                  return ListTile(
                    title: Text(messages ? 'SMS / MMS' : tr('Son aramalar')),
                    trailing: TextButton(
                      onPressed: () => run(() async {
                        await allow(history);
                      }),
                      child: Text(tr('İzin ver')),
                    ),
                  );
                }
                return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(child: Text(tr('Kayıt yok'))),
                );
              }
              final row = entry(rows[index]);
              if (!messages ||
                  (index + 1 < rows.length &&
                      isSameDay(timeAt(index), timeAt(index + 1)) &&
                      timeAt(index).difference(timeAt(index + 1)).inMinutes <
                          5)) {
                return row;
              }
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      '${formatDayLabel(timeAt(index), now)}  ${formatClock(timeAt(index))}',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  row,
                ],
              );
            },
          ),
        ),
        if (messages && person['number'] != null && !failed)
          SmsComposer(
            key: ValueKey(person['number']),
            api: api,
            person: person,
            input: draft,
            onBusy: (value) {
              if (mounted) setState(() => busy = value);
            },
            refresh: load,
          ),
      ],
    );
  }

  Widget historyMenu(DeviceRow p) {
    final theme = Theme.of(context);
    final messages = history == 'texts';
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 12),
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(28),
        child: PopupMenuButton<String>(
          enabled: !busy && !loading,
          icon: const Icon(Icons.more_vert_rounded),
          tooltip: tr('Diğer'),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          onSelected: (action) {
            switch (action) {
              case 'call':
                run(() => call(p));
              case 'prefer':
                run(() => prefer(p));
              case 'merge':
                run(() async {
                  final device = await DeviceInbox.load(api, const []);
                  final key = 'device|sms|${p["match"]}';
                  final row = device.mergeableTexts[key];
                  if (!mounted || row == null) {
                    notice(unavailable);
                    return;
                  }
                  final merged = await showMergeChats(
                    context,
                    api,
                    anchor: device.smsThread(key, row),
                  );
                  if (mounted && merged != null) {
                    await widget.openChat!(merged.members.first.key);
                  }
                });
              case 'link':
                run(() => connect(p));
              case 'unlink':
                run(() async {
                  await api.phone('unlink', key);
                  draft.clear();
                  selected = null;
                  history = 'texts';
                });
              case 'toggle':
                rows = [];
                history = messages ? 'recent' : 'texts';
                load();
              case 'refresh':
                load();
              case 'contacts':
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PhoneScreen(
                      bridge: api,
                      openChat: widget.openChat,
                      knownLinks: widget.knownLinks,
                    ),
                  ),
                );
            }
          },
          itemBuilder: (_) => [
            if (p['number'] != null) ...[
              PopupMenuItem(value: 'call', child: Text(tr('Telefon'))),
              PopupMenuItem(
                value: 'toggle',
                child: Text(messages ? tr('Aramalar') : tr('Mesajlar')),
              ),
              PopupMenuItem(value: 'contacts', child: Text(tr('Kişiler'))),
            ],
            if (p['id'] != null &&
                p['token'] != null &&
                access['dialer'] == true)
              PopupMenuItem(
                value: 'prefer',
                child: Text(tr('Tercih edilen SIM')),
              ),
            if (chat == null &&
                messages &&
                p['match'] != null &&
                p['number'] != null &&
                p['token'] == null &&
                rows.isNotEmpty &&
                widget.openChat != null)
              PopupMenuItem(
                value: 'merge',
                child: Text(tr('Sohbetleri birleştir')),
              ),
            if (p['token'] != null && widget.openChat != null)
              PopupMenuItem(value: 'link', child: Text(tr('Kişiyi bağla'))),
            if (chat != null)
              PopupMenuItem(
                value: 'unlink',
                child: Text(tr('Bağlantıyı kaldır')),
              ),
            PopupMenuItem(value: 'refresh', child: Text(tr('Yenile'))),
          ],
        ),
      ),
    );
  }

  Widget unlink() => TextButton.icon(
    onPressed: () => run(() async {
      await api.phone('unlink', key);
      selected = null;
      history = 'texts';
    }),
    icon: const Icon(Icons.link_off),
    label: Text(tr('Bağlantıyı kaldır')),
  );

  void backToList() {
    draft.clear();
    selected = null;
    load();
  }

  @override
  Widget build(BuildContext context) {
    final p = selected;
    final q = search.text.trim().toLowerCase();
    final visible = q.isEmpty
        ? rows
        : rows
              .where(
                (r) => [
                  r['name'],
                  r['number'],
                  r['label'],
                  r['body'],
                ].whereType<String>().any((v) => v.toLowerCase().contains(q)),
              )
              .toList();
    final tabs = {'people': tr('Kişiler'), 'recent': tr('Son aramalar')};
    final list = p == null && chat == null && widget.initial == null;
    final granted = access[section] == true;
    return PopScope(
      canPop: p == null || chat != null || widget.initial != null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !busy) backToList();
      },
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: p?['name'] == null
              ? null
              : MediaQuery.textScalerOf(context).scale(56).clamp(60.0, 144.0),
          centerTitle: false,
          titleSpacing: 12,
          leading: p == null
              ? null
              : Padding(
                  padding: const EdgeInsetsDirectional.only(start: 10),
                  child: Center(
                    child: Material(
                      shape: const CircleBorder(),
                      color: Theme.of(context).colorScheme.surfaceContainerHigh,
                      child: BackButton(
                        onPressed: () {
                          if (busy) return;
                          if (chat == null && widget.initial == null) {
                            backToList();
                          } else {
                            Navigator.of(context).maybePop();
                          }
                        },
                      ),
                    ),
                  ),
                ),
          title: p == null
              ? Text(chat?.title ?? title)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${p["name"] ?? p["number"] ?? p['label'] ?? p['source']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        fontSize: 18,
                      ),
                    ),
                    if (p['name'] != null)
                      Text(
                        '${p["number"]}',
                        textDirection: TextDirection.ltr,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
          actions: [
            if (p != null)
              historyMenu(p)
            else
              IconButton(
                onPressed: busy ? null : load,
                icon: const Icon(Icons.refresh),
                tooltip: tr('Yenile'),
              ),
            if (list)
              IconButton(
                onPressed: () => run(role),
                icon: Icon(
                  access['dialer'] == true
                      ? Icons.phone_locked_outlined
                      : Icons.settings_phone_outlined,
                ),
                tooltip: tr('Varsayılan telefon'),
              ),
          ],
        ),
        floatingActionButton: list
            ? FloatingActionButton(
                onPressed: () => run(() async {
                  await api.phone('keypad');
                }),
                tooltip: tr('Tuş takımı'),
                child: const Icon(Icons.dialpad),
              )
            : null,
        body: SafeArea(
          child: p != null
              ? historyView(p)
              : Column(
                  children: [
                    if (list)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final t in tabs.entries)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                child: ChoiceChip(
                                  label: Text(t.value),
                                  showCheckmark: false,
                                  selected: section == t.key,
                                  onSelected: busy
                                      ? null
                                      : (_) {
                                          section = t.key;
                                          search.clear();
                                          load();
                                        },
                                ),
                              ),
                          ],
                        ),
                      ),
                    if (list &&
                        !loading &&
                        section == 'people' &&
                        access['texts'] != true)
                      ListTile(
                        leading: const Icon(Icons.sms_outlined),
                        title: const Text('SMS / MMS'),
                        trailing: TextButton(
                          onPressed: () => run(() async {
                            await allow('texts');
                          }),
                          child: Text(tr('İzin ver')),
                        ),
                      ),
                    if (loading) const LinearProgressIndicator(),
                    if (!loading && granted)
                      Padding(
                        padding: const EdgeInsets.all(14),
                        child: TextField(
                          controller: search,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.search),
                            hintText: tr('Ara'),
                            filled: true,
                            fillColor: Theme.of(
                              context,
                            ).colorScheme.surfaceContainerHigh,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(26),
                              borderSide: BorderSide.none,
                            ),
                            isDense: true,
                          ),
                        ),
                      ),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.only(bottom: 88),
                        itemCount: visible.length + 1,
                        itemBuilder: (context, index) {
                          if (index > 0) return entry(visible[index - 1]);
                          if (loading) return const SizedBox.shrink();
                          return Column(
                            children: [
                              if (failed || stale)
                                ListTile(
                                  title: Text(unavailable),
                                  trailing: IconButton(
                                    icon: const Icon(Icons.settings_outlined),
                                    onPressed: api.openAppSettings,
                                  ),
                                ),
                              if ((stale || !granted) && chat != null) unlink(),
                              if (!granted) ...[
                                const SizedBox(height: 54),
                                Icon(
                                  section == 'people'
                                      ? Icons.contacts_outlined
                                      : section == 'recent'
                                      ? Icons.history
                                      : Icons.sms_outlined,
                                  size: 40,
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  tabs[section]!,
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(20),
                                  child: Text(
                                    tr(
                                      'Android kayıtlarını bu ekranda göster. OneChat veritabanına kopyalanmaz.',
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                                FilledButton(
                                  onPressed: () => run(() async {
                                    await allow(section);
                                  }),
                                  child: Text(tr('İzin ver')),
                                ),
                                TextButton(
                                  onPressed: api.openAppSettings,
                                  child: Text(tr('Ayarlar')),
                                ),
                              ] else if (chat != null)
                                ListTile(
                                  title: Text(tr('Kişiyi bağla')),
                                  leading: const Icon(Icons.link),
                                ),
                              if (visible.isEmpty && granted)
                                Padding(
                                  padding: const EdgeInsets.all(32),
                                  child: Text(tr('Kayıt yok')),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
