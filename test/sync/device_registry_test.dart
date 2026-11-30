import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/sync/device_registry.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:coinbree/sync/op.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/rows.dart';

void main() {
  late AppDatabase db;
  late RowStore store;
  late DeviceRegistry reg;
  var now = 1000;
  final self = 'a' * 64, b = 'b' * 64, c = 'c' * 64, d = 'd' * 64;

  setUp(() {
    now = 1000;
    db = AppDatabase.forTesting(NativeDatabase.memory());
    store = RowStore(db, HlcClock(nowMs: () => now++))..deviceId = self;
    reg = DeviceRegistry(db, store);
  });
  tearDown(() => db.close());

  Future<int> cursors() async => (await db.select(db.syncCursors).get()).length;

  test('defaultDeviceName', () {
    expect(
      [
        for (final os in ['android', 'ios', 'macos', 'windows', 'linux', 'x'])
          defaultDeviceName(os),
      ],
      [
        'Android device',
        'iPhone or iPad',
        'Mac',
        'Windows PC',
        'Linux PC',
        'Device',
      ],
    );
  });

  test('isDeviceId', () {
    expect(isDeviceId('0123456789abcdef' * 4), isTrue);
    expect(isDeviceId('a' * 63), isFalse);
    expect(isDeviceId('A' * 64), isFalse);
    expect(isDeviceId('${'a' * 63}g'), isFalse);
  });

  test("registerSelf writes this device's row once", () async {
    await reg.registerSelf(id: self, name: 'Mac', platform: 'macos');
    final first = (await store.read('device', self))!;
    await reg.registerSelf(id: self, name: 'Mac', platform: 'macos');
    expect((await store.read('device', self))!.hlc, first.hlc);
    await reg.registerSelf(id: self, name: 'Work Mac', platform: 'macos');
    expect((await store.read('device', self))!.row['name'], 'Work Mac');
  });

  test('renameSelf rejects an empty name and 41 characters', () async {
    await reg.registerSelf(id: self, name: 'Mac', platform: 'macos');
    expect(() => reg.renameSelf(self, '   '), throwsArgumentError);
    expect(() => reg.renameSelf(self, 'x' * 41), throwsArgumentError);
    await reg.renameSelf(self, '  Home  ');
    expect((await store.read('device', self))!.row['name'], 'Home');
  });

  test('addKnown adds new devices only', () async {
    expect(await reg.addKnown([b, c, b, self, 'not-an-id'], selfId: self), 2);
    expect(await reg.addKnown([b, c], selfId: self), 0);
    expect(await cursors(), 2);
  });

  test('knownIds is sorted and leaves out this device', () async {
    await reg.addKnown([d, b, self], selfId: self);
    expect(await reg.knownIds(), [b, d]);
  });

  test('markSeen stores the time and ignores an unknown device', () async {
    await reg.addKnown([b], selfId: self);
    await reg.markSeen(b, 555);
    await reg.markSeen(c, 777);
    final rows = await db.select(db.syncCursors).get();
    expect([for (final r in rows) (r.deviceId, r.lastSeen)], [(b, 555)]);
  });

  Op device(String id, String name, {bool deleted = false}) => Op(
    table: 'device',
    id: id,
    hlc: 5,
    by: id,
    row: deviceRow(name: name),
    deleted: deleted,
  );

  test('watch lists this device first, then the others', () async {
    await reg.registerSelf(id: self, name: 'Mac', platform: 'macos');
    await reg.addKnown([c, b], selfId: self);
    await store.applyOps([device(c, 'Phone')]);
    final list = await reg.watch(selfId: self).first;
    expect(
      [for (final v in list) (v.id, v.name, v.platform, v.isThisDevice)],
      [
        (self, 'Mac', 'macos', true),
        (c, 'Phone', 'android', false),
        (b, 'Unknown device', '', false),
      ],
    );
  });

  test('watch updates when a device row arrives', () async {
    await reg.addKnown([b], selfId: self);
    final names = <String>[];
    final sub = reg.watch(selfId: null).listen((l) => names.add(l.single.name));
    await pumpEventQueue();
    await store.applyOps([device(b, 'Tablet')]);
    await pumpEventQueue();
    await sub.cancel();
    expect(names.first, 'Unknown device');
    expect(names.last, 'Tablet');
  });

  test('a deleted device row shows as unknown', () async {
    await reg.addKnown([b], selfId: self);
    await store.applyOps([device(b, 'Old', deleted: true)]);
    final list = await reg.watch(selfId: null).first;
    expect(list.single.name, 'Unknown device');
  });

  test(
    'forgetAll marks every device row deleted and clears cursors and outbox',
    () async {
      await reg.registerSelf(id: self, name: 'Mac', platform: 'macos');
      await reg.addKnown([b], selfId: self);
      await store.applyOps([device(b, 'Phone')]);
      await reg.forgetAll();
      expect((await store.read('device', self))!.deleted, isTrue);
      expect((await store.read('device', b))!.deleted, isTrue);
      expect(await cursors(), 0);
      expect(await store.outboxCount(), 0);
    },
  );
}
