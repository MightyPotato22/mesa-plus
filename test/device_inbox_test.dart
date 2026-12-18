import 'package:flutter_test/flutter_test.dart';
import 'package:mesaj_merkezi/core/device_inbox.dart';
import 'package:mesaj_merkezi/core/models.dart';
import 'package:mesaj_merkezi/core/people.dart';

const number = '+12025550143';
const link = {
  'id': 7,
  'token': 'test',
  'number': number,
  'match': number,
  'name': 'Alex',
};
const sms = {
  'id': 'sms-1',
  'number': number,
  'match': number,
  'source': 'SMS',
  'type': 2,
  'time': 800,
  'body': 'See you',
};
const call = {
  'id': 'call-1',
  'number': number,
  'match': number,
  'source': 'call',
  'type': 3,
  'time': 900,
};

Conversation app(
  String key, {
  int? person,
  String title = 'Alex',
  String package = 'com.whatsapp',
}) => Conversation(
  key: key,
  packageName: package,
  title: title,
  isGroup: false,
  lastText: 'See you',
  lastTime: DateTime.fromMillisecondsSinceEpoch(600),
  unread: 1,
  canReply: true,
  personId: person,
  personName: person == null ? null : 'Alex Lee',
);

WaitingPerson waiting(Conversation c) => WaitingPerson(
  key: c.key,
  title: c.title,
  packageName: c.packageName,
  lastTime: c.lastTime,
  lastText: c.lastText,
);

void main() {
  test('only a sent SMS with a complete status gets a delivery receipt', () {
    final phone = LinkedPhone(app('wa'), link, [
      sms,
      {...sms, 'status': null},
      {...sms, 'status': 0},
      {...sms, 'source': 'MMS', 'status': 0},
      {...sms, 'type': 1, 'status': 0},
      {...sms, 'type': 5, 'status': 0},
      {...sms, 'type': 6},
    ]);
    expect(phone.messages.map((m) => m.delivered), [
      false,
      false,
      true,
      false,
      false,
      false,
      false,
    ]);
    expect(phone.messages.where((m) => m.read), isEmpty);
    expect(phone.messages[5].failed, isTrue);
    expect(phone.messages[6].pending, isTrue);
  });

  test(
    'a named SMS notification echo is hidden only for a unique matching sender',
    () {
      final device = DeviceInbox({
        'names': {number: 'Alex'},
        'texts': [
          {...sms, 'type': 1},
        ],
      });
      final apps = [
        app('sms', package: 'com.google.android.apps.messaging'),
        app('wa'),
      ];
      expect(device.project(apps).map((c) => c.key), [
        'device|sms|$number',
        'wa',
      ]);
    },
  );

  test(
    'the merge picker excludes calls, group MMS, senders and existing links',
    () {
      final device = DeviceInbox({
        'links': {'ig': link},
        'calls': [call],
        'texts': [
          sms,
          {...sms, 'match': 'group', 'number': null, 'source': 'MMS'},
          {...sms, 'match': 'Bank', 'number': null},
        ],
      });
      expect(device.mergeableTexts, isEmpty);
    },
  );

  test(
    'A linked number uses the saved contact name even when an app only has a handle',
    () {
      final device = DeviceInbox({
        'links': {'ig': link},
        'texts': [sms],
      });
      final apps = [app('ig', title: 'alex.photo')];
      final entry = groupByPerson(device.project(apps)).single;
      expect(entry.summary.title, 'Alex');
      expect(apps.first.title, 'alex.photo');
      expect(apps.first.personId, isNull);
    },
  );
  test(
    'One number gets a single named row with both filters and separate history targets',
    () {
      final device = DeviceInbox({
        'names': {number: 'Alex'},
        'texts': [sms],
        'calls': [call],
      });
      final apps = [app('wa'), app('ig')];
      final entries = groupByPerson(device.project(apps));
      expect(entries, hasLength(3));
      final first = entries.first;
      expect(first.summary.title, 'Alex');
      expect(first.packages, [callPackage, smsPackage]);
      expect(device.rows[first.latest.key]?['id'], 'call-1');
      expect(device.rows[first.members.last.key]?['id'], 'sms-1');
    },
  );
  test('Only a confirmed link attaches device activity to a merged person', () {
    final device = DeviceInbox({
      'links': {'ig': link},
      'texts': [sms],
      'calls': [call],
    });
    final apps = [app('wa', person: 5), app('ig', person: 5, title: 'a_lee')];
    final projected = device.project(apps);
    final entry = groupByPerson(projected).single;
    expect(entry.summary.title, 'Alex Lee');
    expect(entry.summary.unread, 2);
    expect(entry.members, hasLength(4));
    expect(device.waiting([waiting(apps.first)], projected), isEmpty);
    expect(apps.first.personId, 5);
    expect(apps.first.lastText, 'See you');
  });
  test('Two contact links to the same number never merge separate people', () {
    final device = DeviceInbox({
      'links': {'wa': link, 'ig': link},
      'texts': [sms],
    });
    final apps = [app('wa'), app('ig')];
    expect(groupByPerson(device.project(apps)), hasLength(3));
  });
  test(
    'An exact SMS notification echo is hidden while identical app messages remain',
    () {
      final device = DeviceInbox({
        'owner': 'device.sms',
        'texts': [
          {...sms, 'type': 1},
        ],
      });
      final apps = [
        app('sms', package: 'device.sms', title: number),
        app('wa', title: number),
      ];
      final view = device.project(apps);
      expect(view, hasLength(2));
      expect(view.map((c) => c.key), contains('wa'));
      expect(view.map((c) => c.key), isNot(contains('sms')));
      expect(DeviceInbox().project(apps), apps);
    },
  );
}
