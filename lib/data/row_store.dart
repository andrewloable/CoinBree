import 'dart:convert';

import 'package:drift/drift.dart';

import '../sync/hlc.dart';
import '../sync/op.dart';
import 'app_database.dart';
import 'row_codec.dart';

/// A change typed in on this device.
final class LocalChange {
  const LocalChange({
    required this.table,
    required this.id,
    required this.row,
    this.deleted = false,
  });

  final String table;
  final String id;
  final Map<String, Object?> row;
  final bool deleted;
}

final class ApplyResult {
  const ApplyResult({this.applied = 0, this.ignored = 0, this.invalid = 0});
  final int applied;
  final int ignored;
  final int invalid;
}

/// The one write path for the four synced tables. Applies the merge rule:
/// an operation replaces the stored row only if its (hlc, by, content) is
/// greater. A whole row is replaced or kept, never merged column by column.
final class RowStore {
  RowStore(this.db, this.clock);

  final AppDatabase db;
  final HlcClock clock;

  /// This device's ID (its log's public key, 64 hex characters) once it is
  /// linked; null before. Only a linked device writes to the outbox.
  String? deviceId;

  /// Called after a transaction that wrote an outbox row has committed: the
  /// sync engine flushes the outbox to the log.
  void Function()? onPublished;

  TableInfo<Table, Object?> _info(String table) =>
      db.allTables.firstWhere((t) => t.actualTableName == table);

  /// Raises the clock above every stored hlc.
  Future<void> init() async {
    final union = rowColumns.keys
        .map((t) => 'SELECT max(hlc) AS m FROM $t')
        .join(' UNION ALL ');
    final r = await db
        .customSelect('SELECT max(m) AS m FROM ($union)')
        .getSingle();
    final m = r.data['m'];
    if (m is int) clock.observe(m);
  }

  /// With [dryRun] every decision is made and counted, but nothing is
  /// written and the clock is not touched. With [publish] (the importer), a
  /// linked device also puts the applied operations in the outbox, in
  /// batches of at most [maxOpsPerEntry], in the same transaction.
  /// Operations from other devices are applied without [publish].
  Future<ApplyResult> applyOps(
    List<Op> ops, {
    bool dryRun = false,
    bool publish = false,
  }) async {
    var published = false;
    final r = await db.transaction(() async {
      final done = <Op>[];
      final r = await _apply(ops, dryRun: dryRun, applied: done);
      if (publish && !dryRun && deviceId != null) {
        for (final chunk in chunkOps(done)) {
          await _addToOutbox(chunk);
          published = true;
        }
      }
      return r;
    });
    if (published) onPublished?.call();
    return r;
  }

  /// Operations read from another device's log, applied with the merge
  /// rule (never published), and that device's cursor moved to [applied],
  /// in one transaction: a crash can never skip or half-apply an entry.
  Future<ApplyResult> applyRemote({
    required String deviceId,
    required int applied,
    required List<Op> ops,
  }) => db.transaction(() async {
    final r = await _apply(ops);
    await db.customStatement(
      'INSERT INTO sync_cursor (device_id, applied) VALUES (?, ?) '
      'ON CONFLICT(device_id) DO UPDATE SET applied = excluded.applied',
      [deviceId, applied],
    );
    return r;
  });

  Future<void> _addToOutbox(List<Op> ops) => db
      .into(db.outbox)
      .insert(
        OutboxCompanion.insert(
          ops: jsonEncode([for (final o in ops) o.toJson()]),
        ),
      );

  Future<int> outboxCount() async => (await db.select(db.outbox).get()).length;

  Future<ApplyResult> _apply(
    List<Op> ops, {
    bool dryRun = false,
    List<Op>? applied,
  }) async {
    var appliedCount = 0, ignored = 0, invalid = 0;
    // In a dry run, the versions that would have been written.
    final pending = <String, Op>{};
    for (final op in ops) {
      if (!isValidRow(op.table, op.row) || !isValidId(op.table, op.id)) {
        invalid++;
        continue;
      }
      if (!dryRun) clock.observe(op.hlc);
      final key = '${op.table}|${op.id}';
      final stored = pending[key] ?? await read(op.table, op.id);
      if (stored != null &&
          !incomingWins(
            op,
            storedHlc: stored.hlc,
            storedBy: stored.by,
            storedContent: stored.content,
          )) {
        ignored++;
        continue;
      }
      if (dryRun) {
        pending[key] = op;
      } else {
        await _write(op);
        applied?.add(op);
      }
      appliedCount++;
    }
    return ApplyResult(
      applied: appliedCount,
      ignored: ignored,
      invalid: invalid,
    );
  }

  Future<void> _write(Op op) async {
    final cols = rowColumns[op.table]!.keys.toList();
    final names = [keyColumn(op.table), ...cols, 'hlc', 'hlc_by', 'deleted'];
    final values = [
      op.id,
      ...cols.map((c) => op.row[c]),
      op.hlc,
      op.by,
      op.deleted ? 1 : 0,
    ];
    await db.customInsert(
      'INSERT OR REPLACE INTO ${op.table} (${names.join(', ')}) '
      'VALUES (${List.filled(names.length, '?').join(', ')})',
      variables: [for (final v in values) Variable(v)],
      updates: {_info(op.table)},
    );
  }

  /// Stamps each change with the clock and this device, then applies it.
  /// An invalid row throws ArgumentError and nothing is written.
  Future<List<Op>> writeLocal(List<LocalChange> changes) async {
    var published = false;
    final ops = await db.transaction(() async {
      for (final c in changes) {
        if (!isValidRow(c.table, c.row) || !isValidId(c.table, c.id)) {
          throw ArgumentError('not a valid ${c.table} row');
        }
      }
      final ops = [
        for (final c in changes)
          Op(
            table: c.table,
            id: c.id,
            hlc: clock.next(),
            by: deviceId ?? '',
            row: c.row,
            deleted: c.deleted,
          ),
      ];
      await _apply(ops);
      // One user action, one outbox row, in this same transaction.
      if (deviceId != null) {
        await _addToOutbox(ops);
        published = true;
      }
      return ops;
    });
    if (published) onPublished?.call();
    return ops;
  }

  /// The stored row as an operation, or null.
  Future<Op?> read(String table, String id) async {
    final cols = rowColumns[table];
    if (cols == null) return null;
    final r = await db
        .customSelect(
          'SELECT * FROM $table WHERE ${keyColumn(table)} = ?',
          variables: [Variable.withString(id)],
        )
        .getSingleOrNull();
    return r == null ? null : _toOp(table, r.data);
  }

  static Op _toOp(String table, Map<String, Object?> d) => Op(
    table: table,
    id: d[keyColumn(table)]! as String,
    hlc: d['hlc'] as int,
    by: d['hlc_by'] as String,
    deleted: d['deleted'] == 1,
    row: {for (final c in rowColumns[table]!.keys) c: d[c]},
  );

  /// Every row of the synced tables, deleted ones included, with its stored
  /// version (never a fresh one), by table and then id: a snapshot.
  Future<List<Op>> allOps() async {
    final ops = <Op>[];
    for (final table in rowColumns.keys.toList()..sort()) {
      final rows = db.customSelect(
        'SELECT * FROM $table ORDER BY ${keyColumn(table)}',
      );
      for (final r in await rows.get()) {
        ops.add(_toOp(table, r.data));
      }
    }
    return ops;
  }
}
