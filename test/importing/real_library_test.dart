import 'dart:convert';
import 'dart:io';

import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/money.dart';
import 'package:coinbree/data/reports.dart';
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
    'each Insights view answers in under a second on a real library',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final store = RowStore(
        db,
        HlcClock(nowMs: () => DateTime.now().millisecondsSinceEpoch),
      );
      await Importer(db, store).run(path!);
      final reports = Reports(db);
      final latest =
          (await db
                  .customSelect(
                    'SELECT max(date) AS d FROM txn WHERE deleted = 0',
                  )
                  .getSingle())
              .read<String>('d');
      var slowest = 0;
      var views = 0;
      for (final c in await reports.currencies()) {
        for (final view in <Future<Object> Function()>[
          () =>
              reports.spendingByCategory(c, ReportPeriod.last12Months, latest),
          () => reports.spendingByName(c, ReportPeriod.last12Months, latest),
          () => reports.incomeAgainstSpending(c, latest),
        ]) {
          final w = Stopwatch()..start();
          await view();
          slowest = w.elapsedMilliseconds > slowest
              ? w.elapsedMilliseconds
              : slowest;
          views++;
          expect(w.elapsedMilliseconds, lessThan(1000));
        }
      }
      // ignore: avoid_print
      print('Insights views timed: $views, slowest: $slowest ms');
    },
    skip: path == null
        ? 'set COINBREE_PMDB to the path of a real PocketMoney library'
        : false,
  );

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

  // PocketMoney's own JSON export of the same library, when
  // COINBREE_PM_EXPORT names it: each account's balance is the sum of its
  // listed amounts, worked out apart from the importer's mapping.
  final export = Platform.environment['COINBREE_PM_EXPORT'];
  test(
    "a real library's balances equal PocketMoney's export",
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final store = RowStore(
        db,
        HlcClock(nowMs: () => DateTime.now().millisecondsSinceEpoch),
      );
      await Importer(db, store).run(path!);
      final accounts = {
        for (final a in await AccountRepository(db, store).watchAll().first)
          a.name: a,
      };
      final listed =
          (jsonDecode(File(export!).readAsStringSync())
                  as Map<String, dynamic>)['accounts']
              as List<dynamic>;
      var equal = 0, differ = 0, missing = 0;
      for (final e in listed.cast<Map<String, dynamic>>()) {
        final a = accounts[e['name']];
        if (a == null) {
          missing++;
          continue;
        }
        var sum = 0;
        for (final t
            in (e['transactions'] as List<dynamic>)
                .cast<Map<String, dynamic>>()) {
          sum += parseSignedDecimal(
            t['Amount'] as String,
            decimalsFor(a.currency),
          )!.minor;
        }
        a.balanceMinor == sum ? equal++ : differ++;
      }
      // ignore: avoid_print
      print('accounts equal: $equal, differ: $differ, missing: $missing');
      expect((differ, missing), (0, 0));
    },
    skip: path == null || export == null
        ? 'set COINBREE_PMDB and COINBREE_PM_EXPORT to compare balances'
        : false,
  );
}
