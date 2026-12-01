import 'dart:convert';
import 'dart:typed_data';

import '../sync/op.dart';
import 'row_codec.dart';
import 'row_store.dart';

/// The synced tables that hold the user's data. Device rows belong to a
/// sync key, not to the data, and are left out.
const backupTables = {'account', 'category', 'currency', 'txn'};

/// The newest backup version this build reads; a file holding a currency
/// row is version 2, so an older build refuses it instead of losing rows.
const maxBackupVersion = 2;

/// A backup file, UTF-8 JSON: coinbree_backup 1, created (UTC, ISO 8601)
/// and ops (each Op.toJson()). Restoring sends the operations
/// through the merge rule like any other change.
Uint8List encodeBackup(List<Op> ops, {required DateTime created}) {
  final kept = [
    for (final o in ops)
      if (backupTables.contains(o.table)) o,
  ];
  return Uint8List.fromList(
    utf8.encode(
      jsonEncode({
        'coinbree_backup': kept.any((o) => o.table == 'currency') ? 2 : 1,
        'created': created.toUtc().toIso8601String(),
        'ops': [for (final o in kept) o.toJson()],
      }),
    ),
  );
}

Future<Uint8List> buildBackup(RowStore store, {required DateTime now}) async =>
    encodeBackup(await store.allOps(), created: now);

enum BackupProblem { notABackup, newerVersion }

final class BackupFormatError implements Exception {
  const BackupFormatError(this.problem);
  final BackupProblem problem;
}

final class BackupContent {
  const BackupContent(this.ops, {this.created, this.skipped = 0});
  final List<Op> ops;
  final DateTime? created;

  /// Operations that were malformed, for another table, or not a valid row
  /// or identity.
  final int skipped;
}

/// Throws BackupFormatError when [bytes] is not a backup this version can
/// read; bad operations inside a good file are counted, not thrown.
BackupContent decodeBackup(Uint8List bytes) {
  final Object? json;
  try {
    json = jsonDecode(utf8.decode(bytes));
  } on FormatException {
    throw const BackupFormatError(BackupProblem.notABackup);
  }
  if (json is! Map) throw const BackupFormatError(BackupProblem.notABackup);
  final version = json['coinbree_backup'];
  final list = json['ops'];
  if (version is int && version > maxBackupVersion) {
    throw const BackupFormatError(BackupProblem.newerVersion);
  }
  if (version is! int || list is! List) {
    throw const BackupFormatError(BackupProblem.notABackup);
  }
  final ops = <Op>[];
  var skipped = 0;
  for (final o in list) {
    final op = Op.fromJson(o);
    if (op != null &&
        backupTables.contains(op.table) &&
        isValidRow(op.table, op.row) &&
        isValidId(op.table, op.id)) {
      ops.add(op);
    } else {
      skipped++;
    }
  }
  final created = json['created'];
  return BackupContent(
    ops,
    created: created is String ? DateTime.tryParse(created) : null,
    skipped: skipped,
  );
}
