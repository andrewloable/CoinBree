import '../data/app_database.dart';
import '../data/row_store.dart';
import '../sync/op.dart';
import 'pmdb_mapper.dart';
import 'pmdb_reader.dart';

/// What an import found, and what it will change.
final class ImportSummary {
  const ImportSummary({
    required this.accounts,
    required this.accountsSkipped,
    required this.categoriesNew,
    required this.categoriesMatched,
    required this.expenses,
    required this.incomes,
    required this.transfers,
    required this.brokenTransfers,
    required this.multiSplit,
    required this.rounded,
    required this.skippedOrphanSplits,
    required this.skippedNoAccount,
    required this.skippedBadAmount,
    required this.skippedBadDate,
    required this.skippedNoSplit,
    required this.rowsWithoutId,
    required this.deletions,
    required this.firstDate,
    required this.lastDate,
    required this.willChange,
    required this.unchanged,
    this.currenciesWithRate = 0,
    this.ratesSkipped = 0,
  });

  final int accounts;
  final int accountsSkipped;
  final int categoriesNew;
  final int categoriesMatched;
  final int expenses;
  final int incomes;
  final int transfers;
  final int brokenTransfers;
  final int multiSplit;
  final int rounded;
  final int skippedOrphanSplits;
  final int skippedNoAccount;
  final int skippedBadAmount;
  final int skippedBadDate;
  final int skippedNoSplit;
  final int rowsWithoutId;
  final int deletions;
  final String? firstDate;
  final String? lastDate;

  /// Operations that are applied.
  final int willChange;

  /// Operations ignored because what is stored is the same or newer.
  final int unchanged;

  /// Currencies brought with a typed-in rate, and rates that could not be
  /// read.
  final int currenciesWithRate;
  final int ratesSkipped;
}

/// Imports a PocketMoney library through the one write path. Importing the
/// same file twice changes nothing; a newer copy adds, updates and deletes;
/// a later CoinBree edit wins. One applyOps call, so one transaction.
final class Importer {
  Importer(this.db, this.store);

  final AppDatabase db;
  final RowStore store;

  Future<ImportSummary> preview(String path) => _import(path, dryRun: true);

  Future<ImportSummary> run(String path) => _import(path, dryRun: false);

  Future<ImportSummary> _import(String path, {required bool dryRun}) async {
    final data = readPmdb(path);
    final existing = [
      for (final c in await db.select(db.categories).get())
        ExistingCategory(
          id: c.id,
          name: c.name,
          deleted: c.deleted,
          sort: c.sort,
        ),
    ];
    final basics = mapBasics(data, existing: existing);
    final pieces = mapPieces(data, basics);
    final txns = mapTransfers(pieces.pieces);
    final currencies = mapCurrencies(
      data,
      basics.accountCurrency.values.toSet(),
    );
    final mapped = [...basics.ops, ...currencies.ops, ...txns.ops];
    final deletions = await _deletions(data, {for (final o in mapped) o.id});
    final result = await store.applyOps(
      [...mapped, ...deletions],
      dryRun: dryRun,
      publish: true,
    );
    final dates = [for (final o in txns.ops) o.row['date'] as String]..sort();
    return ImportSummary(
      accounts: basics.accounts,
      accountsSkipped: basics.accountsSkipped,
      categoriesNew: basics.categoriesNew,
      categoriesMatched: basics.categoriesMatched,
      expenses: txns.expenses,
      incomes: txns.incomes,
      transfers: txns.transfers,
      brokenTransfers: txns.brokenTransfers,
      multiSplit: pieces.multiSplit,
      rounded: pieces.rounded,
      skippedOrphanSplits: pieces.skippedOrphanSplits,
      skippedNoAccount: pieces.skippedNoAccount,
      skippedBadAmount: pieces.skippedBadAmount,
      skippedBadDate: pieces.skippedBadDate,
      skippedNoSplit: pieces.skippedNoSplit,
      rowsWithoutId: data.rowsWithoutId,
      deletions: deletions.length,
      firstDate: dates.firstOrNull,
      lastDate: dates.lastOrNull,
      willChange: result.applied,
      unchanged: result.ignored,
      currenciesWithRate: currencies.withRate,
      ratesSkipped: currencies.ratesSkipped,
    );
  }

  /// A row imported earlier whose ID PocketMoney lists as deleted is marked
  /// deleted, with the deletion date as its hlc. An ID still in the file is
  /// left alone.
  Future<List<Op>> _deletions(PmdbData data, Set<String> mappedIds) async {
    final ops = <Op>[];
    for (final d in data.deleted) {
      if (mappedIds.contains(d.id)) continue;
      for (final table in const ['txn', 'account', 'category']) {
        final stored = await store.read(table, d.id);
        if (stored == null) continue;
        ops.add(
          Op(
            table: table,
            id: d.id,
            hlc: hlcFromPmDate(d.date),
            by: importAuthor,
            row: stored.row,
            deleted: true,
          ),
        );
      }
    }
    return ops;
  }
}
