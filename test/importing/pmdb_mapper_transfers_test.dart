import 'package:coinbree/data/row_codec.dart';
import 'package:coinbree/importing/pmdb_mapper.dart';
import 'package:coinbree/sync/op.dart';
import 'package:flutter_test/flutter_test.dart';

Piece piece(
  String id,
  int minor, {
  String account = 'A1',
  String? split,
  String? linked,
  String name = '',
  int hlc = 1,
  String date = '2026-11-28',
  int createdAt = 100,
}) => Piece(
  id: id,
  transactionId: id,
  splitId: split,
  linkedSplitId: linked,
  accountId: account,
  signedMinor: minor,
  name: name,
  date: date,
  categoryId: null,
  createdAt: createdAt,
  hlc: hlc, //
);

Piece p({
  int minor = -10000,
  String? linked = 'S2',
  String name = 'To savings',
  int hlc = 5,
}) => piece('T1', minor, split: 'S1', linked: linked, name: name, hlc: hlc);
Piece q({
  int minor = 10000,
  String? linked = 'S1',
  String account = 'A2',
  String name = '',
  int hlc = 9,
}) => piece(
  'T2',
  minor,
  account: account,
  split: 'S2',
  linked: linked,
  name: name,
  hlc: hlc,
  createdAt: 200,
);

MappedTxns map(List<Piece> pieces) {
  final m = mapTransfers(pieces);
  for (final o in m.ops) {
    expect(isValidRow(o.table, o.row), isTrue, reason: '${o.row}');
  }
  return m;
}

List<(String, Object?)> kinds(List<Op> ops) => [
  for (final o in ops) (o.id, o.row['kind']),
];

void main() {
  test('a linked pair becomes one transfer', () {
    final m = map([p(), q()]);
    final o = m.ops.single;
    expect((o.id, o.by, o.hlc), ('T1', 'pocketmoney', 9));
    expect(o.row, {
      'kind': 'transfer',
      'amount_minor': 10000,
      'name': 'To savings',
      'account_id': 'A1',
      'to_account_id': 'A2',
      'to_amount_minor': 10000,
      'category_id': null,
      'date': '2026-11-28',
      'created_at': 100, //
    });
    expect(
      (m.transfers, m.expenses, m.incomes, m.brokenTransfers),
      (1, 0, 0, 0),
    );
  });

  test('the order of the two pieces does not matter', () {
    expect(
      map([q(), p()]).ops.single.toJson(),
      map([p(), q()]).ops.single.toJson(),
    );
  });

  test('the ID is the money-out side\'s', () {
    final out = piece('Z9', -300, split: 'Sz', linked: 'Sa');
    final into = piece('A0', 300, account: 'A2', split: 'Sa', linked: 'Sz');
    expect(map([into, out]).ops.single.id, 'Z9');
  });

  test('a pair across currencies carries both amounts', () {
    final o = map([p(minor: -56000), q(minor: 1000)]).ops.single;
    expect((o.row['amount_minor'], o.row['to_amount_minor']), (56000, 1000));
  });

  test('the amounts are kept as they are in one currency too', () {
    final o = map([p(minor: -500), q(minor: 499)]).ops.single;
    expect((o.row['amount_minor'], o.row['to_amount_minor']), (500, 499));
  });

  test('the hlc is the later of the two sides', () {
    expect(map([p(hlc: 5), q(hlc: 9)]).ops.single.hlc, 9);
    expect(map([p(hlc: 12), q(hlc: 9)]).ops.single.hlc, 12);
  });

  test('the name falls back to the positive side', () {
    expect(
      map([p(name: ''), q(name: 'From wallet')]).ops.single.row['name'],
      'From wallet',
    );
  });

  test('a missing partner gives an ordinary transaction and is counted', () {
    final m = map([p(linked: 'S9')]);
    expect(kinds(m.ops), [('T1', 'expense')]);
    expect(m.brokenTransfers, 1);
  });

  test('a one-sided link is broken', () {
    final m = map([p(), q(linked: null)]);
    expect(kinds(m.ops), [('T1', 'expense'), ('T2', 'income')]);
    expect(m.brokenTransfers, 1);
  });

  test('both sides negative is broken', () {
    final m = map([p(), q(minor: -10000)]);
    expect(kinds(m.ops), [('T1', 'expense'), ('T2', 'expense')]);
    expect((m.brokenTransfers, m.expenses), (2, 2));
  });

  test('both sides zero is broken', () {
    final m = map([p(minor: 0), q(minor: 0)]);
    expect(m.ops, hasLength(2));
    expect(m.brokenTransfers, 2);
  });

  test('the same account on both sides is broken', () {
    final m = map([p(), q(account: 'A1')]);
    expect(kinds(m.ops), [('T1', 'expense'), ('T2', 'income')]);
    expect(m.brokenTransfers, 2);
  });

  test('a piece with no link is an ordinary transaction', () {
    final m = map([piece('E', -5), piece('I', 7)]);
    expect(
      (m.expenses, m.incomes, m.transfers, m.brokenTransfers),
      (1, 1, 0, 0),
    );
  });

  test('two pairs in one list do not mix', () {
    final m = map([
      piece('a1', -100, split: 'sa1', linked: 'sa2'),
      piece('b1', -200, split: 'sb1', linked: 'sb2'),
      piece('a2', 100, account: 'A2', split: 'sa2', linked: 'sa1'),
      piece('b2', 200, account: 'A3', split: 'sb2', linked: 'sb1'),
    ]);
    expect(
      [
        for (final o in m.ops)
          (o.id, o.row['to_account_id'], o.row['amount_minor']),
      ],
      [('a1', 'A2', 100), ('b1', 'A3', 200)],
    );
  });

  test('a piece cannot be used in two transfers', () {
    final r = piece('T3', 10000, account: 'A3', split: 'S3', linked: 'S1');
    final m = map([p(), q(), r]);
    expect(kinds(m.ops), [('T1', 'transfer'), ('T3', 'income')]);
    expect((m.transfers, m.brokenTransfers), (1, 1));
  });

  test('operations come out at the position of the negative piece', () {
    final m = map([q(), piece('X', -1), p()]);
    expect(m.ops.map((o) => o.id), ['X', 'T1']);
  });

  test('mapping twice gives equal operations', () {
    List<Object> run() => [
      for (final o in map([p(), q(), piece('E', -5)]).ops) o.toJson(),
    ];
    expect(run(), run());
  });
}
