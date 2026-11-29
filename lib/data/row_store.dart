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
  RowStore(this.db, this.clock, {String Function()? author})
    : _author = author ?? (() => '');

  final AppDatabase db;
  final HlcClock clock;
  final String Function() _author;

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
  /// written and the clock is not touched.
  Future<ApplyResult> applyOps(List<Op> ops, {bool dryRun = false}) =>
      db.transaction(() => _apply(ops, dryRun: dryRun));

  Future<ApplyResult> _apply(List<Op> ops, {bool dryRun = false}) async {
    var applied = 0, ignored = 0, invalid = 0;
    // In a dry run, the versions that would have been written.
    final pending = <String, Op>{};
    for (final op in ops) {
      if (!isValidRow(op.table, op.row)) {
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
      }
      applied++;
    }
    return ApplyResult(applied: applied, ignored: ignored, invalid: invalid);
  }

  Future<void> _write(Op op) async {
    final cols = rowColumns[op.table]!.keys.toList();
    final names = ['id', ...cols, 'hlc', 'hlc_by', 'deleted'];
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
  Future<List<Op>> writeLocal(List<LocalChange> changes) =>
      db.transaction(() async {
        for (final c in changes) {
          if (!isValidRow(c.table, c.row)) {
            throw ArgumentError('not a valid ${c.table} row');
          }
        }
        final ops = [
          for (final c in changes)
            Op(
              table: c.table,
              id: c.id,
              hlc: clock.next(),
              by: _author(),
              row: c.row,
              deleted: c.deleted,
            ),
        ];
        await _apply(ops);
        return ops;
      });

  /// The stored row as an operation, or null.
  Future<Op?> read(String table, String id) async {
    final cols = rowColumns[table];
    if (cols == null) return null;
    final r = await db
        .customSelect(
          'SELECT * FROM $table WHERE id = ?',
          variables: [Variable.withString(id)],
        )
        .getSingleOrNull();
    if (r == null) return null;
    final d = r.data;
    return Op(
      table: table,
      id: id,
      hlc: d['hlc'] as int,
      by: d['hlc_by'] as String,
      deleted: d['deleted'] == 1,
      row: {for (final c in cols.keys) c: d[c]},
    );
  }
}
