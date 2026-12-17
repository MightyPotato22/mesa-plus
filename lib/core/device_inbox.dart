import '../l10n/l10n.dart';
import 'bridge.dart';
import 'models.dart';
import 'people.dart';

typedef DeviceRow = Map<String, Object?>;

DeviceRow deviceRow(Object? value) => Map<String, Object?>.from(value as Map);
List<DeviceRow> deviceRows(Object? value) =>
    (value as List? ?? const []).map(deviceRow).toList();

const smsPackage = 'onechat.sms';
const callPackage = 'onechat.calls';
const deviceChanged = 'device-records';

bool isDevice(Conversation c) =>
    c.packageName == smsPackage || c.packageName == callPackage;

String callLabel(Object? type) => switch (type) {
  1 => tr('Gelen arama'),
  2 => tr('Giden arama'),
  3 => tr('Cevapsız'),
  4 => tr('Sesli posta'),
  5 => tr('Reddedilen arama'),
  6 => tr('Engellenen arama'),
  _ => tr('Arama kaydı'),
};

DateTime deviceTime(DeviceRow row) =>
    DateTime.fromMillisecondsSinceEpoch(row['time'] as int);

/// A view over Android providers. Never pass a synthetic key to MessageStore.
class DeviceInbox {
  DeviceInbox([DeviceRow data = const {}])
    : links = {
        for (final e in (data['links'] as Map? ?? {}).entries)
          e.key as String: deviceRow(e.value),
      },
      names = data['names'] as Map? ?? const {},
      owner = data['owner'] as String?,
      texts = deviceRows(data['texts']),
      calls = deviceRows(data['calls']);

  final Map<String, DeviceRow> links;
  final Map names;
  final String? owner;
  final List<DeviceRow> texts, calls;
  final rows = <String, DeviceRow>{};

  static Future<DeviceInbox> load(
    CoreBridge api,
    List<Conversation> apps,
  ) async {
    try {
      return DeviceInbox(
        deviceRow(
          await api.phone('deviceInbox', {
            'keys': [
              for (final c in apps)
                if (!c.isGroup) c.key,
            ],
          }),
        ),
      );
    } catch (_) {
      return DeviceInbox();
    }
  }

  /// Group only with a validated, explicit link. Matching display names
  /// (including two contacts named Alex) never authorizes a merge.
  List<Conversation> project(List<Conversation> apps) {
    rows.clear();
    if (texts.isEmpty && calls.isEmpty) return apps;
    final result = <Conversation>[];
    final targets = <String, Set<InboxEntry>>{};
    final groups = groupByPerson(apps);
    for (final group in groups) {
      final matches = {
        for (final c in group.members)
          if (links[c.key]?['match'] case final String n) n,
      };
      if (matches.length == 1) {
        (targets[matches.single] ??= {}).add(group);
      }
    }
    final attached = <InboxEntry, List<Conversation>>{};
    final byNumber = <Object, List<DeviceRow>>{};
    for (final r in [...texts, ...calls]) {
      final id = r['match'] ?? r['id'];
      if (id != null) (byNumber[id] ??= []).add(r);
    }
    final owners = {
      owner,
      'com.google.android.apps.messaging',
      'com.samsung.android.messaging',
    };
    final bySender = <String, List<Conversation>>{};
    for (final c in apps) {
      if (owners.contains(c.packageName) &&
          !c.isGroup &&
          c.personId == null &&
          !links.containsKey(c.key)) {
        final sender = c.title.replaceAll(RegExp(r'[ ()-]'), '');
        (bySender[sender] ??= []).add(c);
      }
    }
    final echoes = <String>{};
    for (final sms in texts) {
      if (sms['type'] != 1 || sms['body'] == null || sms['number'] == null) {
        continue;
      }
      final matches = bySender[sms['number']]?.where(
        (c) =>
            c.lastText == sms['body'] &&
            c.lastTime.difference(deviceTime(sms)).abs().inSeconds <= 60,
      );
      if (matches?.length == 1) echoes.add(matches!.single.key);
    }
    var nextId = -1;
    final ids = <InboxEntry, int>{};
    for (final e in byNumber.entries) {
      final candidates = targets[e.key];
      final group = candidates?.length == 1 ? candidates!.single : null;
      final summary = group?.summary;
      final contactName = group?.members
          .map((m) => links[m.key]?['name'])
          .whereType<String>()
          .firstOrNull;
      final personName = summary?.personName ?? contactName ?? summary?.title;
      final id = group == null
          ? (e.value.length > 1 ? nextId-- : null)
          : ids.putIfAbsent(group, () => group.personId ?? nextId--);
      for (final r in e.value) {
        final phone = r['source'] == 'call';
        final key = 'device|${phone ? "call" : "sms"}|${e.key}';
        rows[key] = r;
        final name =
            personName ??
            names[r['number']] ??
            r['label'] ??
            r['number'] ??
            r['source'];
        final member = Conversation(
          key: key,
          packageName: phone ? callPackage : smsPackage,
          title: '$name',
          isGroup: false,
          lastText: phone
              ? callLabel(r['type'])
              : '${r["body"] ?? r["source"]}',
          lastTime: deviceTime(r),
          unread: 0,
          canReply: false,
          personId: id,
          personName: personName,
        );
        if (group == null) {
          result.add(member);
        } else {
          (attached[group] ??= []).add(member);
        }
      }
    }
    for (final group in groups) {
      final id = ids[group];
      if (id == null) {
        result.addAll(group.members.where((c) => !echoes.contains(c.key)));
      } else {
        result.addAll(
          group.members.map(
            (c) => c.personId == id && c.personName != null
                ? c
                : c.withPerson(id, attached[group]!.first.title),
          ),
        );
        result.addAll(attached[group]!);
      }
    }
    int rank(Conversation c) => c.pinned
        ? 0
        : c.reminded
        ? 1
        : c.important
        ? 2
        : 3;
    result.sort((a, b) {
      final diff = rank(a).compareTo(rank(b));
      return diff == 0 ? b.lastTime.compareTo(a.lastTime) : diff;
    });
    return result;
  }

  List<WaitingPerson> waiting(
    List<WaitingPerson> people,
    List<Conversation> all,
  ) {
    final byKey = {for (final c in all) c.key: c};
    final sent = <Object?, DateTime>{
      for (final row in texts)
        if (row['type'] == 2) row['match']: deviceTime(row),
    };
    final replied = <int, DateTime>{};
    for (final c in all) {
      final id = c.personId;
      final time = sent[links[c.key]?['match']];
      if (id == null || time == null) continue;
      if (replied[id] == null || time.isAfter(replied[id]!)) replied[id] = time;
    }
    final seen = <int>{};
    return [
      for (final p in people)
        if (byKey[p.key] case final c?)
          if (c.personId == null || seen.add(c.personId!))
            if (!(replied[c.personId]?.isAfter(p.lastTime) ?? false))
              WaitingPerson(
                key: p.key,
                title: c.personName ?? p.title,
                packageName: p.packageName,
                lastTime: p.lastTime,
                lastText: p.lastText,
                avatarPath: p.avatarPath ?? c.avatarPath,
              ),
    ];
  }
}

/// Resolve a link again on resume, on provider changes, and after editing a
/// person's membership. The native send path checks the contact token again.
class LinkedPhone {
  LinkedPhone(this.anchor, this.person, this.rows);
  final Conversation anchor;
  final DeviceRow person;
  final List<DeviceRow> rows;

  static Future<LinkedPhone?> read(
    CoreBridge api,
    List<Conversation> members,
  ) async {
    if (members.any((m) => m.isGroup)) return null;
    final links = <String, (Conversation, DeviceRow)>{};
    try {
      for (final m in members) {
        final raw = await api.phone('linked', {'key': m.key});
        if (raw == null) continue;
        final row = deviceRow(raw);
        links[row['number'] as String] = (m, row);
      }
      // Never pick a destination silently when two numbers were linked.
      if (links.length != 1) return null;
      final (anchor, person) = links.values.single;
      final status = deviceRow(await api.phone('status'));
      final owners = {
        'com.google.android.apps.messaging',
        'com.samsung.android.messaging',
        await api.phone('smsOwner'),
      };
      if (members.any((m) => owners.contains(m.packageName))) return null;
      final rows = status['texts'] == true
          ? deviceRows(await api.phone('texts', {'number': person['number']}))
          : <DeviceRow>[];
      return LinkedPhone(anchor, person, rows);
    } catch (_) {
      return null;
    }
  }

  late final route = Conversation(
    key: 'device|${person['number']}',
    packageName: smsPackage,
    title: '${person['name']} · ${person['number']}',
    isGroup: false,
    lastText: '',
    lastTime: rows.isEmpty
        ? DateTime.fromMillisecondsSinceEpoch(0)
        : deviceTime(rows.first),
    unread: 0,
    canReply: true,
  );

  late final messages = [
    for (final (i, r) in rows.indexed)
      Message(
        id: 'device:${r['id'] ?? i}',
        conversationKey: route.key,
        sender: null,
        text: '${r['body'] ?? r['source']}',
        time: deviceTime(r),
        outgoing: r['type'] != 1,
      ),
  ];
}
