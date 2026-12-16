import 'dart:typed_data';
import '../core/apps.dart';
import 'package:flutter/material.dart';
import '../core/bridge.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../l10n/l10n.dart';

typedef _Row = Map<String, Object?>;
_Row _row(Object? value) => Map<String, Object?>.from(value as Map);
List<_Row> _rows(Object? value) => (value as List).map(_row).toList();

class PhoneScreen extends StatefulWidget {
  const PhoneScreen({super.key, required this.bridge, this.chat});
  final CoreBridge bridge;
  final Conversation? chat;
  @override
  State<PhoneScreen> createState() => _PhoneState();
}

class _PhoneState extends State<PhoneScreen> with WidgetsBindingObserver {
  final search = TextEditingController();
  String section = 'people';
  _Row access = {};
  List<_Row> rows = [];
  _Row? selected;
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
    load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !busy) load();
  }

  Future<void> load() async {
    final current = ++version;
    final tab = section;
    setState(() {
      loading = true;
      failed = false;
      rows = [];
      stale = false;
    });
    try {
      final status = _row(await api.phone('status'));
      final data = <_Row>[];
      var target = selected;
      var invalid = false;
      if (chat != null) {
        target = null;
        if (status['people'] == true) {
          try {
            final link = await api.phone('linked', key);
            if (link != null) target = _row(link);
          } catch (_) {
            invalid = true;
          }
        }
      } else if (target?['token'] != null) {
        try {
          target = _row(await api.phone('validate', target));
        } catch (_) {
          target = null;
          invalid = true;
        }
      } else if (target != null && status[tab] != true) {
        target = null;
      }
      if (target == null) {
        if (status[tab] == true) data.addAll(_rows(await api.phone(tab)));
      } else {
        for (final source in ['recent', 'texts']) {
          if (status[source] != true) continue;
          final batch = _rows(await api.phone(source));
          data.addAll(batch.where((r) => r['number'] == target!['number']));
        }
        final skipEcho =
            chat != null &&
            status['texts'] == true &&
            {
              'com.google.android.apps.messaging',
              'com.samsung.android.messaging',
              await api.phone('smsOwner'),
            }.contains(chat!.packageName);
        if (chat != null && !skipEcho) {
          for (final m in await api.messages(chat!.key)) {
            if (!m.deleted) {
              data.add({
                'time': m.time.millisecondsSinceEpoch,
                'source': MessagingApp.of(chat!.packageName).name,
                'type': m.outgoing ? 2 : 1,
                'body': m.text,
                'app': true,
              });
            }
          }
        }
        data.sort((a, b) => (b['time'] as int).compareTo(a['time'] as int));
      }
      if (!mounted || current != version) return;
      setState(() {
        access = status;
        selected = target;
        rows = data;
        stale = invalid;
      });
    } catch (_) {
      if (mounted && current == version) {
        setState(() {
          failed = true;
          selected = null;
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
        await load();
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

  Future<void> choose(_Row record) async {
    if (record['number'] == null) return;
    final person = record['token'] != null
        ? record
        : <String, Object?>{'number': record['number']};
    if (chat != null) {
      if (!await confirm(
        tr('Kişiyi bağla'),
        '${chat!.title}\n↔\n${person["name"]}\n${person["number"]}',
        tr('Bağla'),
      )) {
        return;
      }
      await api.phone('link', {...key, ...person});
    }
    search.clear();
    selected = person;
  }

  Future<void> call(_Row person) async {
    final direct = access['dialer'] == true;
    if (direct && !await allow('call')) return;
    List<_Row> routes = [];
    if (direct && access['accounts'] == true) {
      routes = _rows(await api.phone('routes', person));
    }
    if (!mounted) return;
    final route = await showModalBottomSheet<_Row>(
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
                      ? Icons.star_rounded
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

  Future<void> prefer(_Row person) async {
    if (!await allow('accounts')) return;
    final routes = _rows(await api.phone('routes', person));
    if (!mounted) return;
    if (routes.isEmpty) {
      notice(unavailable);
      return;
    }
    final option = await showModalBottomSheet<_Row>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final r in routes)
              ListTile(
                leading: Icon(
                  r['preferred'] == true ? Icons.star : Icons.sim_card_outlined,
                ),
                title: Text('${r["name"]}'),
                onTap: () => Navigator.pop(ctx, r),
              ),
            ListTile(
              title: Text(tr('Temizle')),
              onTap: () => Navigator.pop(ctx, <_Row>{}),
            ),
          ],
        ),
      ),
    );
    if (option != null) await api.phone('prefer', {...person, ...option});
  }

  Future<void> compose(_Row person) async {
    var body = '';
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          18,
          20,
          20 + MediaQuery.viewInsetsOf(ctx).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${person["number"]}',
              style: Theme.of(ctx).textTheme.titleLarge,
              textDirection: TextDirection.ltr,
            ),
            TextField(
              onChanged: (v) => body = v,
              autofocus: true,
              minLines: 2,
              maxLines: 5,
              maxLength: 1600,
              decoration: InputDecoration(hintText: tr('Mesaj yaz')),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, 'send'),
              icon: const Icon(Icons.sms_outlined),
              label: Text(tr('SMS gönder')),
            ),
            TextButton.icon(
              onPressed: () => Navigator.pop(ctx, 'compose'),
              icon: const Icon(Icons.attach_file),
              label: Text(tr('Mesajlarda aç · MMS')),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    final args = {...person, 'body': body};
    if (action == 'compose') {
      await api.phone('compose', args);
      return;
    }
    if (body.trim().isEmpty) return;
    final plan = _row(await api.phone('smsPlan', {'body': body}));
    if ((plan['subscription'] as int) < 0 || (plan['parts'] as int) > 10) {
      if (await confirm(
        tr('Mesajlarda aç · MMS'),
        '${person["number"]}\n\n$body',
        tr('Devam'),
      )) {
        await api.phone('compose', args);
      }
      return;
    }
    if (!await confirm(
      tr('SMS gönder'),
      '${person["number"]}\n${plan["parts"]} × SMS · ${tr("Varsayılan SIM · Ücret uygulanabilir")}\n\n$body',
      tr('Gönder'),
    )) {
      return;
    }
    if (!await allow('send')) {
      if (await confirm(
        tr('Mesajlarda aç · MMS'),
        '${person["number"]}\n\n$body',
        tr('Devam'),
      )) {
        await api.phone('compose', args);
      }
      return;
    }
    Object? batch;
    try {
      batch = await api.phone('send', {
        ...args,
        'subscription': plan['subscription'],
      });
    } catch (_) {
      notice(tr('Durum bilinmiyor. Mesajları kontrol edin.'));
      return;
    }
    var result = 'pending';
    for (var i = 0; i < 6 && mounted && result == 'pending'; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      result = await api.phone('receipt', {'batch': batch}) as String;
    }
    notice(switch (result) {
      'sent' => tr('Gönderildi'),
      'failed' => tr('Gönderilemedi.'),
      _ => tr('Durum bilinmiyor. Mesajları kontrol edin.'),
    });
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

  Widget entry(_Row r) {
    final contact = r['token'] != null;
    final source = r['source'];
    final isCall = source == 'call' && r['app'] != true;
    final kind = r['type'];
    final missed = isCall && kind == 3;
    final date = contact
        ? null
        : DateTime.fromMillisecondsSinceEpoch(r['time'] as int);
    final name = r['name'] ?? r['label'] ?? r['number'] ?? '—';
    final direction = switch (kind) {
      1 => '↙',
      2 => '↗',
      3 => '↙',
      5 => '×',
      _ => '·',
    };
    final receipt =
        source == 'SMS' && r['app'] != true && kind == 2 && r['status'] == 0
        ? ' ✓✓'
        : '';
    final info = contact
        ? '${r["number"]}'
        : isCall
        ? (missed ? tr('Cevapsız') : '$direction ${r["seconds"]} s')
        : '$direction $source$receipt · ${r["body"] ?? ""}';
    return ListTile(
      leading: Icon(
        contact
            ? Icons.person_outline
            : isCall
            ? (missed
                  ? Icons.call_missed_rounded
                  : kind == 2
                  ? Icons.call_made
                  : Icons.call_received)
            : r['app'] == true
            ? Icons.chat_bubble_outline
            : Icons.sms_outlined,
        color: missed ? Theme.of(context).colorScheme.error : null,
      ),
      title: Text(
        selected == null ? '$name' : info,
        maxLines: selected == null ? 1 : 6,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: selected == null
          ? Text(info, maxLines: 2, overflow: TextOverflow.ellipsis)
          : null,
      trailing: date == null
          ? null
          : Text(
              formatListTime(date, DateTime.now()),
              style: Theme.of(context).textTheme.labelSmall,
            ),
      onTap: selected == null && r['number'] != null
          ? () => run(() => choose(r))
          : !contact
          ? () => showDialog<void>(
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
            )
          : null,
    );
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
    final tabs = {
      'people': tr('Kişiler'),
      'recent': tr('Son aramalar'),
      'texts': 'SMS / MMS',
    };
    final list = p == null && chat == null;
    final granted = access[section] == true;
    return PopScope(
      canPop: p == null || chat != null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !busy) {
          selected = null;
          load();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(chat?.title ?? title),
          actions: [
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
                      ? Icons.phone_locked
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
          child: Column(
            children: [
              if (list)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final t in tabs.entries)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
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
              if (loading) const LinearProgressIndicator(),
              if (!loading && p == null && granted)
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: TextField(
                    controller: search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: tr('Ara'),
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
                              icon: const Icon(Icons.settings),
                              onPressed: api.openAppSettings,
                            ),
                          ),
                        if ((stale || p != null || !granted) && chat != null)
                          TextButton.icon(
                            onPressed: () => run(() async {
                              await api.phone('unlink', key);
                              selected = null;
                            }),
                            icon: const Icon(Icons.link_off),
                            label: Text(tr('Bağlantıyı kaldır')),
                          ),
                        if (p != null) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                            child: Text(
                              '${p["name"] ?? p["number"]}',
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                          ),
                          if (p['name'] != null)
                            SelectableText(
                              '${p["number"]}',
                              textDirection: TextDirection.ltr,
                            ),
                          Padding(
                            padding: const EdgeInsets.all(14),
                            child: Wrap(
                              spacing: 10,
                              alignment: WrapAlignment.center,
                              children: [
                                FilledButton.icon(
                                  onPressed: () => run(() => call(p)),
                                  icon: const Icon(Icons.call),
                                  label: Text(tr('Telefon')),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () => run(() => compose(p)),
                                  icon: const Icon(Icons.sms_outlined),
                                  label: const Text('SMS'),
                                ),
                                if (p['token'] != null &&
                                    access['dialer'] == true)
                                  IconButton(
                                    icon: const Icon(Icons.sim_card_outlined),
                                    tooltip: tr('Tercih edilen SIM'),
                                    onPressed: () => run(() => prefer(p)),
                                  ),
                              ],
                            ),
                          ),
                          for (final t in ['recent', 'texts'])
                            if (access[t] != true)
                              ListTile(
                                title: Text(tabs[t]!),
                                trailing: TextButton(
                                  onPressed: () => run(() async {
                                    await allow(t);
                                  }),
                                  child: Text(tr('İzin ver')),
                                ),
                              ),
                          const Divider(),
                        ] else if (!granted) ...[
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
                        if (visible.isEmpty && (granted || p != null))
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
