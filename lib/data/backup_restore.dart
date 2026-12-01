import 'dart:typed_data';

import '../sync/op.dart';
import 'backup_file.dart';
import 'row_store.dart';

/// What a backup file holds, and what restoring it does or would do.
final class RestoreSummary {
  const RestoreSummary({
    required this.accounts,
    required this.categories,
    required this.transactions,
    required this.willChange,
    required this.unchanged,
    required this.skipped,
    required this.created,
  });

  /// Rows in the file per table, deleted ones not counted.
  final int accounts;
  final int categories;
  final int transactions;

  /// Operations the merge rule applies; the rest are already here or older.
  final int willChange;
  final int unchanged;

  /// Operations the file holds that cannot be used.
  final int skipped;
  final DateTime? created;
}

/// Restores a backup file through the merge rule, like any other change:
/// restoring twice, or restoring an old file, never undoes a newer change.
final class BackupRestore {
  BackupRestore(this.store);

  final RowStore store;

  /// Every decision made and counted; nothing written.
  Future<RestoreSummary> preview(Uint8List bytes) => _go(bytes, dryRun: true);

  /// One transaction; on a linked device the applied rows are published.
  Future<RestoreSummary> run(Uint8List bytes) => _go(bytes, dryRun: false);

  Future<RestoreSummary> _go(Uint8List bytes, {required bool dryRun}) async {
    final content = decodeBackup(bytes);
    final r = await store.applyOps(
      content.ops,
      dryRun: dryRun,
      publish: !dryRun,
    );
    int live(String table) =>
        content.ops.where((Op o) => o.table == table && !o.deleted).length;
    return RestoreSummary(
      accounts: live('account'),
      categories: live('category'),
      transactions: live('txn'),
      willChange: r.applied,
      unchanged: r.ignored,
      skipped: content.skipped + r.invalid,
      created: content.created,
    );
  }
}
