import 'dart:io';

import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/importing/importer.dart';
import 'package:coinbree/importing/pmdb_mapper.dart';
import 'package:coinbree/importing/pmdb_reader.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs against a real PocketMoney library only when COINBREE_PMDB names
/// one. It prints counts only: never a name, amount, date or ID.
void main() {
  final path = Platform.environment['COINBREE_PMDB'];
  test(
    'a real library balances',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final store = RowStore(
        db,
        HlcClock(nowMs: () => DateTime.now().millisecondsSinceEpoch),
      );
      final summary = await Importer(db, store).run(path!);

      // The same mapping the importer used, for the expected values.
      final data = readPmdb(path);
      final basics = mapBasics(data, existing: const []);
      final pieces = mapPieces(data, basics).pieces;

      final rows = await db.select(db.txn).get();
      expect(rows.length, pieces.length - summary.transfers);

      final expected = <String, int>{};
      for (final p in pieces) {
        expected[p.accountId] = (expected[p.accountId] ?? 0) + p.signedMinor;
      }
      final accounts = await AccountRepository(db, store).watchAll().first;
      var mismatched = 0;
      for (final a in accounts) {
        if (a.balanceMinor != (expected[a.id] ?? 0)) mismatched++;
      }
      expect(mismatched, 0);

      final again = await Importer(db, store).run(path);
      expect(again.willChange, 0);

      // ignore: avoid_print
      print(
        'transactions in the file: ${data.transactions.length}, '
        'rows: ${rows.length}, transfers: ${summary.transfers}, '
        'accounts: ${accounts.length}, broken transfers: '
        '${summary.brokenTransfers}, rounded: ${summary.rounded}',
      );
    },
    skip: path == null
        ? 'set COINBREE_PMDB to run this against a real library'
        : false,
  );
}
