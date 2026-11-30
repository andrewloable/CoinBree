import 'package:drift/drift.dart';

import '../data/app_database.dart';
import '../data/row_store.dart';
import '../security/log_cipher.dart';
import 'op.dart';

/// Every row this device holds, with the version it already has (stored hlc
/// and author), as sealed log entries of at most [maxOpsPerEntry] rows. A
/// device that has these rows ignores all of it under the merge rule.
Future<List<Uint8List>> buildSnapshot(RowStore store, LogCipher cipher) async =>
    [
      for (final chunk in chunkOps(await store.allOps()))
        cipher.seal(encodeEntry(chunk)),
    ];

/// Writes a snapshot into this device's own log when that log is empty
/// (first link, lost P2P storage, a changed key) and there is something to
/// write. Outbox rows saved before the snapshot was built are in it, so they
/// are removed once the append has succeeded. Returns the entries appended.
Future<int> writeSnapshotIfNeeded({
  required AppDatabase db,
  required RowStore store,
  required LogCipher cipher,
  required int ownLogLength,
  required Future<void> Function(List<Uint8List> entries) append,
}) async {
  if (ownLogLength > 0) return 0;
  final last =
      await (db.selectOnly(db.outbox)..addColumns([db.outbox.seq.max()]))
          .map((r) => r.read(db.outbox.seq.max()))
          .getSingle();
  final entries = await buildSnapshot(store, cipher);
  if (entries.isEmpty) return 0;
  await append(entries);
  if (last != null) {
    await (db.delete(
      db.outbox,
    )..where((o) => o.seq.isSmallerOrEqualValue(last))).go();
  }
  return entries.length;
}
