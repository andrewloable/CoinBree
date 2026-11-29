import 'package:coinbree/data/row_codec.dart';
import 'package:coinbree/importing/pmdb_mapper.dart';
import 'package:coinbree/importing/pmdb_reader.dart';
import 'package:flutter_test/flutter_test.dart';

const cur = [
  PmCurrency(id: 'C1', code: 'PHP'),
  PmCurrency(id: 'CJ', code: 'JPY'),
  PmCurrency(id: 'CK', code: 'KWD'),
];
const accounts = [
  PmAccount(id: 'A1', currency: 'C1'),
  PmAccount(id: 'AJ', currency: 'CJ'),
  PmAccount(id: 'AK', currency: 'CK'),
  PmAccount(id: 'AX', currency: 'missing'),
];
const k1 = PmCategory(id: 'K1', name: 'Food');

PmTransaction txn({
  String id = 'T1',
  int? sqlId = 1,
  String account = 'A1',
  String? date = '2026-11-28',
  String? name = 'Groceries',
  int? index = 0,
  int? useSum = 1,
  String? amount,
  String? modified,
}) => PmTransaction(
  id: id,
  sqlId: sqlId,
  account: account,
  date: date,
  name: name,
  index: index,
  useSumOfSplits: useSum,
  amount: amount,
  lastModificationDate: modified,
);

PmSplit split({
  String id = 'S1',
  int? sqlId = 1,
  String transaction = 'T1',
  int? index = 0,
  String? amount = '-250',
  String? category = 'K1',
  String? modified,
  String? linked,
}) => PmSplit(
  id: id,
  sqlId: sqlId,
  transaction: transaction,
  index: index,
  amount: amount,
  category: category,
  lastModificationDate: modified,
  linkedSplit: linked,
);

MappedPieces map(
  List<PmTransaction> t,
  List<PmSplit> s, {
  List<ExistingCategory> existing = const [],
}) {
  final data = PmdbData(
    currencies: cur,
    accounts: accounts,
    categories: const [k1],
    transactions: t,
    splits: s,
    deleted: const [],
    rowsWithoutId: 0,
  );
  final m = mapPieces(data, mapBasics(data, existing: existing));
  for (final p in m.pieces) {
    final o = pieceToOp(p);
    expect(isValidRow(o.table, o.row), isTrue, reason: '${o.row}');
  }
  return m;
}

void main() {
  test('one split, negative: an expense', () {
    final m = map([txn()], [split()]);
    final p = m.pieces.single;
    expect(
      (p.id, p.transactionId, p.splitId, p.signedMinor, p.categoryId),
      ('T1', 'T1', 'S1', -25000, 'K1'),
    );
    final o = pieceToOp(p);
    expect((o.table, o.id, o.by), ('txn', 'T1', 'pocketmoney'));
    expect(o.row, {
      'kind': 'expense',
      'amount_minor': 25000,
      'name': 'Groceries',
      'account_id': 'A1',
      'to_account_id': null,
      'to_amount_minor': null,
      'category_id': 'K1',
      'date': '2026-11-28',
      'created_at': p.createdAt, //
    });
  });

  test('positive: an income', () {
    final o = pieceToOp(map([txn()], [split(amount: '1234.5')]).pieces.single);
    expect((o.row['kind'], o.row['amount_minor']), ('income', 123450));
  });

  test('zero: an expense of zero', () {
    final o = pieceToOp(map([txn()], [split(amount: '0')]).pieces.single);
    expect((o.row['kind'], o.row['amount_minor']), ('expense', 0));
  });

  test('no category stays empty', () {
    expect(
      map([txn()], [split(category: null)]).pieces.single.categoryId,
      isNull,
    );
  });

  test('a category the file does not contain stays empty', () {
    expect(
      map([txn()], [split(category: 'K9')]).pieces.single.categoryId,
      isNull,
    );
  });

  test('the category follows the mapping', () {
    final m = map(
      [txn()],
      [split()],
      existing: const [
        ExistingCategory(
          id: 'starter-food',
          name: 'Food',
          deleted: false,
          sort: 0,
        ),
      ],
    );
    expect(m.pieces.single.categoryId, 'starter-food');
  });

  test('two splits give two transactions', () {
    final m = map(
      [txn()],
      [
        split(amount: '-100'),
        split(id: 'S2', sqlId: 2, index: 1, amount: '-50', category: null),
      ],
    );
    expect(m.pieces.map((p) => (p.id, p.name, p.signedMinor, p.categoryId)), [
      ('T1', 'Groceries', -10000, 'K1'),
      ('S2', 'Groceries', -5000, null),
    ]);
    expect(m.multiSplit, 1);
  });

  test('splits are ordered by index, then sqlID', () {
    final m = map(
      [txn()],
      [
        split(id: 'Sc', sqlId: 3, index: 1, amount: '-3'),
        split(id: 'Sb', sqlId: 9, index: 0, amount: '-2'),
        split(id: 'Sa', sqlId: 4, index: 0, amount: '-1'),
      ],
    );
    expect(m.pieces.map((p) => (p.id, p.signedMinor)), [
      ('T1', -100),
      ('Sb', -200),
      ('Sc', -300),
    ]);
  });

  test('a transaction that does not use its splits takes its own amount', () {
    final m = map([txn(useSum: 0, amount: '-75')], [split(amount: null)]);
    final p = m.pieces.single;
    expect((p.id, p.signedMinor, p.categoryId), ('T1', -7500, 'K1'));
  });

  test(
    'a transaction that does not use its splits and has none still imports',
    () {
      final p = map([txn(useSum: 0, amount: '-75')], []).pieces.single;
      expect(
        (p.id, p.signedMinor, p.categoryId, p.splitId),
        ('T1', -7500, null, null),
      );
    },
  );

  test('too many decimals are rounded and counted', () {
    final m = map([txn()], [split(amount: '1.005')]);
    expect((m.pieces.single.signedMinor, m.rounded), (101, 1));
  });

  test('the decimals follow the account\'s currency', () {
    final m = map(
      [txn(account: 'AJ'), txn(id: 'T2', sqlId: 2, account: 'AK')],
      [
        split(amount: '-1234'),
        split(id: 'S2', sqlId: 2, transaction: 'T2', amount: '1.5'),
      ],
    );
    expect(m.pieces.map((p) => p.signedMinor), [-1234, 1500]);
  });

  test('created_at keeps the day\'s order and depends only on the row', () {
    final t = txn(index: 3, sqlId: 2042);
    final alone = map([t], [split()]).pieces.single.createdAt;
    expect(alone, 1795824000000 + 3000 + 42);
    final crowded = map(
      [txn(id: 'T0', sqlId: 7, index: 1), t, txn(id: 'T9', sqlId: 9, index: 9)],
      [
        split(id: 'S0', transaction: 'T0'),
        split(),
        split(id: 'S9', transaction: 'T9'),
      ],
    );
    expect(crowded.pieces.firstWhere((p) => p.id == 'T1').createdAt, alone);
  });

  test('a huge or missing index is clamped', () {
    expect(
      map([txn(index: 999999, sqlId: 0)], [split()]).pieces.single.createdAt,
      1795824000000 + 86399000,
    );
    expect(
      map([txn(index: null, sqlId: null)], [split()]).pieces.single.createdAt,
      1795824000000,
    );
    expect(
      map([txn(index: -5, sqlId: 0)], [split()]).pieces.single.createdAt,
      1795824000000,
    );
  });

  test('hlc is the later of the transaction and the split', () {
    expect(
      map(
        [txn(modified: '2026-11-01 00:00:00')],
        [split(modified: '2026-11-28 08:00:00')],
      ).pieces.single.hlc,
      1795852800000000,
    );
    expect(
      map(
        [txn(modified: '2026-11-28 08:00:00')],
        [split(modified: '2026-11-01 00:00:00')],
      ).pieces.single.hlc,
      1795852800000000,
    );
  });

  test('an orphan split is skipped and counted', () {
    final m = map([txn()], [split(), split(id: 'S9', transaction: 'nope')]);
    expect((m.pieces.length, m.skippedOrphanSplits), (1, 1));
  });

  test('a transaction of a skipped account is skipped and counted', () {
    final m = map(
      [txn(account: 'AX'), txn(id: 'T2', account: 'gone')],
      [split(), split(id: 'S2', transaction: 'T2')],
    );
    expect(
      (m.pieces.length, m.skippedNoAccount, m.skippedOrphanSplits),
      (0, 2, 0),
    );
  });

  test('a split with no amount is skipped and counted', () {
    final m = map(
      [txn(id: 'T1'), txn(id: 'T2', sqlId: 2), txn(id: 'T3', sqlId: 3)],
      [
        split(amount: null),
        split(id: 'S2', transaction: 'T2', amount: ''),
        split(id: 'S3', transaction: 'T3', amount: 'abc'),
      ],
    );
    expect((m.pieces.length, m.skippedBadAmount), (0, 3));
  });

  test(
    'a transaction that does not use its splits with no amount is skipped',
    () {
      final m = map([txn(useSum: 0, amount: null)], []);
      expect((m.pieces.length, m.skippedBadAmount), (0, 1));
    },
  );

  test('a transaction with no split is skipped and counted', () {
    final m = map([txn(), txn(id: 'T2', useSum: null)], []);
    expect((m.pieces.length, m.skippedNoSplit), (0, 2));
  });

  test('a bad date is skipped and counted', () {
    final m = map(
      [
        txn(id: 'T1', date: '2026-02-30'),
        txn(id: 'T2', date: '28/11/2026'),
        txn(id: 'T3', date: null),
      ],
      [
        split(),
        split(id: 'S2', transaction: 'T2'),
        split(id: 'S3', transaction: 'T3'),
      ],
    );
    expect((m.pieces.length, m.skippedBadDate), (0, 3));
  });

  test('names are cut to 200 and null is empty', () {
    final m = map(
      [txn(name: 'n' * 300), txn(id: 'T2', name: null)],
      [split(), split(id: 'S2', transaction: 'T2')],
    );
    expect(m.pieces.map((p) => p.name.length), [200, 0]);
  });

  test('transactions come out by date, index and sqlID', () {
    final m = map(
      [
        txn(id: 'late', date: '2026-11-29'),
        txn(id: 'b', sqlId: 5, index: 1),
        txn(id: 'a', sqlId: 9, index: 1),
        txn(id: 'first', sqlId: 50, index: 0),
      ],
      [
        split(transaction: 'late'),
        split(id: 's2', transaction: 'b'),
        split(id: 's3', transaction: 'a'),
        split(id: 's4', transaction: 'first'),
      ],
    );
    expect(m.pieces.map((p) => p.id), ['first', 'b', 'a', 'late']);
  });

  test('mapping twice gives equal pieces', () {
    List<Object> run() => [
      for (final p in map(
        [txn(), txn(id: 'T2', sqlId: 2)],
        [split(), split(id: 'S2', transaction: 'T2', amount: '3')],
      ).pieces)
        pieceToOp(p).toJson(),
    ];
    expect(run(), run());
  });

  test('the linked split is carried for the transfer step', () {
    expect(
      map([txn()], [split(linked: 'S77')]).pieces.single.linkedSplitId,
      'S77',
    );
  });
}
