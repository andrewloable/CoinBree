import 'package:coinbree/data/row_codec.dart';
import 'package:coinbree/importing/pmdb_mapper.dart';
import 'package:coinbree/importing/pmdb_reader.dart';
import 'package:coinbree/sync/op.dart';
import 'package:flutter_test/flutter_test.dart';

PmdbData data({
  List<PmCurrency> currencies = const [PmCurrency(id: 'C1', code: 'PHP')],
  List<PmAccount> accounts = const [],
  List<PmCategory> categories = const [],
}) => PmdbData(
  currencies: currencies,
  accounts: accounts,
  categories: categories,
  transactions: const [],
  splits: const [],
  deleted: const [],
  rowsWithoutId: 0,
);

MappedBasics map(PmdbData d, [List<ExistingCategory> existing = const []]) {
  final m = mapBasics(d, existing: existing);
  for (final o in m.ops) {
    expect(
      isValidRow(o.table, o.row),
      isTrue,
      reason: '${o.table} ${o.id} ${o.row}',
    );
    expect(o.by, importAuthor);
  }
  return m;
}

Op cat(MappedBasics m, String id) =>
    m.ops.firstWhere((o) => o.table == 'category' && o.id == id);

void main() {
  test('hlcFromPmDate', () {
    expect(hlcFromPmDate('2026-11-28 08:00:00'), 1795852800000000);
    expect(hlcFromPmDate('1970-01-01 00:00:01'), 1000000);
    for (final t in [
      null,
      '',
      '2026-11-28',
      '2026-13-01 00:00:00',
      '2026-02-30 00:00:00',
      'garbage',
      '2026-11-28 24:00:00',
    ]) {
      expect(hlcFromPmDate(t), 0, reason: '$t');
    }
  });

  test('colourFromPm', () {
    expect(colourFromPm('1.000000 0.000000 0.000000 1.000000'), '#FF0000');
    expect(colourFromPm('0.250000 0.500000 1.000000 1.000000'), '#4080FF');
    expect(colourFromPm('0 0 0 1'), '#000000');
    expect(colourFromPm('2.000000 -1.000000 0.5 1'), '#FF0080');
    for (final t in [null, '1 2', 'a b c d', '1  0 0 1']) {
      expect(colourFromPm(t), '#7D8491', reason: '$t');
    }
  });

  test('accountTypeFromPm', () {
    expect(accountTypeFromPm('ICAccountType.CashAccount'), 'cash');
    expect(accountTypeFromPm('ICAccountType.CheckingAccount'), 'bank');
    expect(accountTypeFromPm('ICAccountType.SavingsAccount'), 'savings');
    expect(accountTypeFromPm('ICAccountType.AssetsAccount'), 'asset');
    expect(accountTypeFromPm('ICAccountType.CreditCardAccount'), 'card');
    expect(accountTypeFromPm('ICAccountType.LoanAccount'), 'other');
    expect(accountTypeFromPm(null), 'other');
  });

  test('an account maps field by field', () {
    final m = map(
      data(
        accounts: const [
          PmAccount(
            id: 'A1',
            name: 'Wallet',
            type: 'ICAccountType.CashAccount',
            currency: 'C1',
            includedInTotal: 1,
            hidden: 0,
            number: '123',
            index: 4,
            lastModificationDate: '2026-11-28 08:00:00',
          ),
        ],
      ),
    );
    final o = m.ops.single;
    expect(
      (o.table, o.id, o.hlc, o.by, o.deleted),
      ('account', 'A1', 1795852800000000, 'pocketmoney', false),
    );
    expect(o.row, {
      'name': 'Wallet',
      'type': 'cash',
      'currency': 'PHP',
      'opening_balance_minor': 0,
      'in_total': 1, 'archived': 0, 'note': '123', 'sort': 4, //
    });
    expect(m.accountCurrency, {'A1': 'PHP'});
    expect((m.accounts, m.accountsSkipped), (1, 0));
  });

  test('hidden and not included map to archived and not in total', () {
    final o = map(
      data(
        accounts: const [
          PmAccount(id: 'A1', currency: 'C1', includedInTotal: 0, hidden: 1),
        ],
      ),
    ).ops.single;
    expect((o.row['in_total'], o.row['archived']), (0, 1));
  });

  test('an account with an unknown currency is skipped and counted', () {
    final m = map(
      data(
        accounts: const [
          PmAccount(id: 'A1', currency: 'nope'),
          PmAccount(id: 'A2', currency: 'C1'),
        ],
      ),
    );
    expect(m.ops.map((o) => o.id), ['A2']);
    expect((m.accounts, m.accountsSkipped), (1, 1));
    expect(m.accountCurrency.keys, ['A2']);
  });

  test('a currency code that is not three letters skips the account', () {
    final m = map(
      data(
        currencies: const [
          PmCurrency(id: 'C1', code: 'P1'),
          PmCurrency(id: 'C2', code: 'usd'),
          PmCurrency(id: 'C3'),
        ],
        accounts: const [
          PmAccount(id: 'A1', currency: 'C1'),
          PmAccount(id: 'A2', currency: 'C2'),
          PmAccount(id: 'A3', currency: 'C3'),
        ],
      ),
    );
    expect(m.ops.map((o) => (o.id, o.row['currency'])), [('A2', 'USD')]);
    expect(m.accountsSkipped, 2);
  });

  test('nulls take their defaults', () {
    final o = map(
      data(
        accounts: const [PmAccount(id: 'A1', currency: 'C1')],
      ),
    ).ops.single;
    expect(
      (
        o.row['name'],
        o.row['note'],
        o.row['sort'],
        o.row['in_total'],
        o.row['archived'],
        o.row['type'],
        o.hlc,
      ),
      ('Account', '', 0, 1, 0, 'other', 0),
    );
  });

  test('long names and notes are cut to 200', () {
    final o = map(
      data(
        accounts: [
          PmAccount(
            id: 'A1',
            currency: 'C1',
            name: 'n' * 300,
            number: 'x' * 300,
          ),
        ],
      ),
    ).ops.single;
    expect(
      ((o.row['name'] as String).length, (o.row['note'] as String).length),
      (200, 200),
    );
  });

  test('a top-level category is created with its ID', () {
    final m = map(
      data(
        categories: const [
          PmCategory(
            id: 'K1',
            name: 'Food',
            parent: '-12345',
            color: '1 0 0 1',
            index: 2,
          ),
        ],
      ),
    );
    final o = cat(m, 'K1');
    expect(o.row, {
      'name': 'Food',
      'colour': '#FF0000',
      'archived': 0,
      'sort': 2,
    });
    expect(m.categoryId, {'K1': 'K1'});
    expect((m.categoriesNew, m.categoriesMatched), (1, 0));
  });

  test('a child is named Parent: Child', () {
    final m = map(
      data(
        categories: const [
          PmCategory(id: 'K1', name: 'Food', parent: 'top'),
          PmCategory(id: 'K2', name: 'Lunch', parent: 'K1'),
        ],
      ),
    );
    expect(cat(m, 'K2').row['name'], 'Food: Lunch');
  });

  test('three levels', () {
    final m = map(
      data(
        categories: const [
          PmCategory(id: 'K3', name: 'C', parent: 'K2'),
          PmCategory(id: 'K1', name: 'A', parent: 'top'),
          PmCategory(id: 'K2', name: 'B', parent: 'K1'),
        ],
      ),
    );
    expect(cat(m, 'K3').row['name'], 'A: B: C');
  });

  test('a parent loop does not hang', () {
    final m = map(
      data(
        categories: const [
          PmCategory(id: 'X', name: 'x', parent: 'Y'),
          PmCategory(id: 'Y', name: 'y', parent: 'X'),
        ],
      ),
    );
    expect(m.ops, hasLength(2));
    for (final o in m.ops) {
      expect((o.row['name'] as String).length, lessThanOrEqualTo(200));
    }
  });

  test('an empty name becomes Unnamed', () {
    final m = map(
      data(
        categories: const [PmCategory(id: 'K1', name: '')],
      ),
    );
    expect(cat(m, 'K1').row['name'], 'Unnamed');
  });

  test('an existing category with the same ID is used', () {
    final m = map(
      data(
        categories: const [PmCategory(id: 'K1', name: 'Food')],
      ),
      const [
        ExistingCategory(id: 'K1', name: 'Meals', deleted: false, sort: 0),
      ],
    );
    expect(m.ops, isEmpty);
    expect(m.categoryId, {'K1': 'K1'});
    expect((m.categoriesNew, m.categoriesMatched), (0, 1));
  });

  test('an existing deleted category with the same ID is still the target', () {
    final m = map(
      data(
        categories: const [PmCategory(id: 'K1', name: 'Food')],
      ),
      const [ExistingCategory(id: 'K1', name: 'Food', deleted: true, sort: 0)],
    );
    expect(m.ops, isEmpty);
    expect(m.categoryId, {'K1': 'K1'});
  });

  test('an existing category with the same name is used, ignoring case', () {
    final m = map(
      data(
        categories: const [PmCategory(id: 'K1', name: 'Food')],
      ),
      const [
        ExistingCategory(
          id: 'starter-food',
          name: 'food',
          deleted: false,
          sort: 0,
        ),
      ],
    );
    expect(m.ops, isEmpty);
    expect(m.categoryId, {'K1': 'starter-food'});
    expect(m.categoriesMatched, 1);
  });

  test('a deleted category is not matched by name', () {
    final m = map(
      data(
        categories: const [PmCategory(id: 'K1', name: 'Food')],
      ),
      const [
        ExistingCategory(
          id: 'starter-food',
          name: 'Food',
          deleted: true,
          sort: 0,
        ),
      ],
    );
    expect(m.categoryId, {'K1': 'K1'});
    expect(m.categoriesNew, 1);
  });

  test('several name matches take the lowest sort, then the lowest id', () {
    final m = map(
      data(
        categories: const [PmCategory(id: 'K1', name: 'Food')],
      ),
      const [
        ExistingCategory(id: 'b', name: 'Food', deleted: false, sort: 1),
        ExistingCategory(id: 'c', name: 'Food', deleted: false, sort: 5),
        ExistingCategory(id: 'a', name: 'FOOD', deleted: false, sort: 1),
      ],
    );
    expect(m.categoryId, {'K1': 'a'});
  });

  test('the same ID wins over the same name', () {
    final m = map(
      data(
        categories: const [PmCategory(id: 'K1', name: 'Food')],
      ),
      const [
        ExistingCategory(
          id: 'starter-food',
          name: 'Food',
          deleted: false,
          sort: 0,
        ),
        ExistingCategory(
          id: 'K1',
          name: 'Something else',
          deleted: false,
          sort: 9,
        ),
      ],
    );
    expect(m.categoryId, {'K1': 'K1'});
  });

  test('two new categories with the same full name are both created', () {
    final m = map(
      data(
        categories: const [
          PmCategory(id: 'K1', name: 'Food'),
          PmCategory(id: 'K2', name: 'Food'),
        ],
      ),
    );
    expect(m.ops.map((o) => o.id), ['K1', 'K2']);
    expect(m.categoriesNew, 2);
  });

  test('operations come out in a stable order', () {
    final d = data(
      accounts: const [
        PmAccount(id: 'A1', currency: 'C1'),
        PmAccount(id: 'A2', currency: 'C1'),
      ],
      categories: const [
        PmCategory(id: 'K1', name: 'a'),
        PmCategory(id: 'K2', name: 'b', parent: 'K1'),
      ],
    );
    final a = map(d).ops.map((o) => o.toJson()).toList();
    final b = map(d).ops.map((o) => o.toJson()).toList();
    expect(a, b);
    expect(a.map((j) => j['table']), [
      'account',
      'account',
      'category',
      'category',
    ]);
  });

  group('mapCurrencies', () {
    const stamp = '2026-11-01 10:00:00';
    PmCurrency c(String id, String? code, Object? rate) => PmCurrency(
      id: id,
      code: code,
      changeRate: rate as String?,
      lastModificationDate: stamp,
    );

    MappedCurrencies cur(List<PmCurrency> cs, Set<String> used) {
      final m = mapCurrencies(data(currencies: cs), used);
      for (final o in m.ops) {
        expect(isValidRow(o.table, o.row), isTrue, reason: '${o.id} ${o.row}');
        expect(isValidId(o.table, o.id), isTrue, reason: o.id);
        expect(
          (o.table, o.by, o.hlc),
          ('currency', importAuthor, hlcFromPmDate(stamp)),
        );
      }
      return m;
    }

    Map<String, (String, Object?)> rows(MappedCurrencies m) => {
      for (final o in m.ops) o.id: (o.row['rate']! as String, o.row['main']),
    };

    test('a rate is imported in canonical form', () {
      final m = cur(
        [c('C1', 'PHP', '1'), c('C2', 'usd', '56.50')],
        {'PHP', 'USD'},
      );
      expect(rows(m)['USD'], ('56.5', 0));
      expect(m.withRate, 1);
    });

    test('the currency with rate 1 becomes the main currency', () {
      final m = cur(
        [c('C1', 'USD', '56.5'), c('C2', 'PHP', '1.00'), c('C3', 'EUR', '61')],
        {'PHP', 'USD', 'EUR'},
      );
      expect(rows(m), {'USD': ('56.5', 0), 'PHP': ('', 1), 'EUR': ('61', 0)});
    });

    test('two currencies with rate 1: the first is main', () {
      final m = cur(
        [c('C1', 'PHP', '1'), c('C2', 'EUR', '1.0')],
        {'PHP', 'EUR'},
      );
      expect(rows(m), {'PHP': ('', 1), 'EUR': ('1', 0)});
    });

    test('a currency no account uses is not imported', () {
      final m = cur([c('C1', 'PHP', '1'), c('C2', 'USD', '56')], {'PHP'});
      expect(rows(m).keys, ['PHP']);
    });

    test('a rate that does not parse is left empty and counted', () {
      final m = cur(
        [
          c('C1', 'PHP', '1'),
          c('C2', 'USD', 'abc'),
          c('C3', 'EUR', ''),
          c('C4', 'JPY', '0'),
          c('C5', 'GBP', null),
        ],
        {'PHP', 'USD', 'EUR', 'JPY', 'GBP'},
      );
      expect(m.ratesSkipped, 4);
      expect(m.withRate, 0);
      for (final code in ['USD', 'EUR', 'JPY', 'GBP']) {
        expect(rows(m)[code], ('', 0), reason: code);
      }
    });

    test('a code that is not three letters is left out', () {
      final m = cur(
        [c('C1', 'PHP', '1'), c('C2', 'DOLLAR', '56'), c('C3', null, '2')],
        {'PHP', 'DOLLAR'},
      );
      expect(rows(m).keys, ['PHP']);
    });
  });
}
