import 'package:drift/drift.dart' show InsertMode, Value;

import '../data/app_database.dart';
import '../data/row_store.dart';

String defaultDeviceName(String operatingSystem) => switch (operatingSystem) {
  'android' => 'Android device',
  'ios' => 'iPhone or iPad',
  'macos' => 'Mac',
  'windows' => 'Windows PC',
  'linux' => 'Linux PC',
  _ => 'Device',
};

final _deviceId = RegExp(r'^[0-9a-f]{64}$');

/// A device's ID is the public key of its log, as 64 lower-case hex digits.
bool isDeviceId(String s) => _deviceId.hasMatch(s);

const unknownDeviceName = 'Unknown device';

final class DeviceView {
  const DeviceView({
    required this.id,
    required this.name,
    required this.platform,
    required this.isThisDevice,
    this.lastSeenMs,
  });

  final String id;
  final String name;
  final String platform;
  final bool isThisDevice;
  final int? lastSeenMs;
}

/// The devices this one knows. The synced device table holds each device's
/// name; the local sync_cursor table is the list of logs to copy. There is
/// no "remove this device": dropping a log could drop the only copy of what
/// that device wrote.
final class DeviceRegistry {
  DeviceRegistry(this.db, this.store);

  final AppDatabase db;
  final RowStore store;

  Future<void> _writeSelf(String id, String name, String platform) =>
      store.writeLocal([
        LocalChange(
          table: 'device',
          id: id,
          row: {'name': name, 'platform': platform},
        ),
      ]);

  /// Writes this device's row only when it is missing or differs.
  Future<void> registerSelf({
    required String id,
    required String name,
    required String platform,
  }) async {
    final had = await store.read('device', id);
    if (had != null &&
        !had.deleted &&
        had.row['name'] == name &&
        had.row['platform'] == platform) {
      return;
    }
    await _writeSelf(id, name, platform);
  }

  Future<void> renameSelf(String id, String name) async {
    final n = name.trim();
    if (n.isEmpty || n.length > 40) {
      throw ArgumentError('a device name has 1 to 40 characters');
    }
    final had = await store.read('device', id);
    await _writeSelf(id, n, (had?.row['platform'] as String?) ?? '');
  }

  /// Adds a cursor (applied 0) for each new, valid ID other than this
  /// device's. Returns how many were added.
  Future<int> addKnown(Iterable<String> ids, {required String selfId}) async {
    final have = {...await knownIds()};
    var added = 0;
    for (final id in ids) {
      if (!isDeviceId(id) || id == selfId || !have.add(id)) continue;
      await db
          .into(db.syncCursors)
          .insert(
            SyncCursorsCompanion.insert(deviceId: id, applied: 0),
            mode: InsertMode.insertOrIgnore,
          );
      added++;
    }
    return added;
  }

  Future<List<String>> knownIds() async =>
      [for (final r in await db.select(db.syncCursors).get()) r.deviceId]
        ..sort();

  Future<void> markSeen(String id, int nowMs) async {
    await (db.update(db.syncCursors)..where((c) => c.deviceId.equals(id)))
        .write(SyncCursorsCompanion(lastSeen: Value(nowMs)));
  }

  /// This device first, then every known device by name and then ID.
  Stream<List<DeviceView>> watch({required String? selfId}) => db
      .customSelect('SELECT 1', readsFrom: {db.syncCursors, db.devices})
      .watch()
      .asyncMap((_) => _list(selfId));

  Future<List<DeviceView>> _list(String? selfId) async {
    final rows = {
      for (final d in await db.select(db.devices).get())
        if (!d.deleted) d.id: d,
    };
    DeviceView view(String id, {int? lastSeen, bool self = false}) =>
        DeviceView(
          id: id,
          name: rows[id]?.name ?? unknownDeviceName,
          platform: rows[id]?.platform ?? '',
          isThisDevice: self,
          lastSeenMs: lastSeen,
        );
    final others =
        [
          for (final c in await db.select(db.syncCursors).get())
            if (c.deviceId != selfId) view(c.deviceId, lastSeen: c.lastSeen),
        ]..sort((a, b) {
          final byName = a.name.compareTo(b.name);
          return byName != 0 ? byName : a.id.compareTo(b.id);
        });
    return [if (selfId != null) view(selfId, self: true), ...others];
  }

  /// For a sync key change: every device row is marked deleted, and every
  /// cursor and outbox row is removed.
  Future<void> forgetAll() => db.transaction(() async {
    final live = [
      for (final d in await db.select(db.devices).get())
        if (!d.deleted) d,
    ];
    if (live.isNotEmpty) {
      await store.writeLocal([
        for (final d in live)
          LocalChange(
            table: 'device',
            id: d.id,
            row: {'name': d.name, 'platform': d.platform},
            deleted: true,
          ),
      ]);
    }
    await db.delete(db.syncCursors).go();
    await db.delete(db.outbox).go();
  });
}
