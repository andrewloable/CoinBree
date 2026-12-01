import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/row_codec.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/rows.dart';

void main() {
  test('each table\'s row has exactly its keys', () {
    const account = AccountRow(
      id: 'a',
      name: 'n',
      type: 'cash',
      currency: 'PHP',
      openingBalanceMinor: 0,
      inTotal: true,
      archived: false,
      note: '',
      sort: 0,
      hlc: 1,
      hlcBy: '',
      deleted: false, //
    );
    const category = CategoryRow(
      id: 'c',
      name: 'n',
      colour: '#000000',
      archived: false,
      sort: 0,
      hlc: 1,
      hlcBy: '',
      deleted: false, //
    );
    const txn = TxnRow(
      id: 't',
      kind: 'expense',
      amountMinor: 1,
      name: 'n',
      accountId: 'a',
      date: '2026-01-05',
      createdAt: 0,
      hlc: 1,
      hlcBy: '',
      deleted: false, //
    );
    const device = DeviceRow(
      id: 'd',
      name: 'n',
      platform: 'ios',
      hlc: 1,
      hlcBy: '',
      deleted: false,
    );
    expect(accountToRow(account).keys.toSet(), accountRow().keys.toSet());
    expect(categoryToRow(category).keys.toSet(), categoryRow().keys.toSet());
    expect(txnToRow(txn).keys.toSet(), txnRow().keys.toSet());
    expect(deviceToRow(device).keys.toSet(), deviceRow().keys.toSet());
    expect(isValidRow('account', accountToRow(account)), isTrue);
    expect(isValidRow('category', categoryToRow(category)), isTrue);
    expect(isValidRow('txn', txnToRow(txn)), isTrue);
    expect(isValidRow('device', deviceToRow(device)), isTrue);
  });

  test('a currency row has exactly the keys rate and main', () {
    const c = CurrencyRow(
      code: 'USD',
      rate: '56.25',
      main: true,
      hlc: 1,
      hlcBy: '',
      deleted: false,
    );
    expect(currencyToRow(c), {'rate': '56.25', 'main': 1});
    expect(currencyToRow(c).keys.toSet(), rowColumns['currency']!.keys.toSet());
  });

  test('isValidRow for currency', () {
    expect(isValidRow('currency', currencyRow()), isTrue);
    expect(isValidRow('currency', currencyRow(rate: '')), isTrue);
    expect(isValidRow('currency', currencyRow(rate: '7')), isTrue);
    expect(isValidRow('currency', currencyRow(rate: '0.${'1' * 10}')), isTrue);
    for (final bad in [
      currencyRow(rate: '1,5'),
      currencyRow(rate: 'abc'),
      currencyRow(rate: '1.${'1' * 11}'),
      currencyRow(rate: '1.'),
      currencyRow(rate: '-1'),
      currencyRow(main: 2),
      {'rate': '1'},
    ]) {
      expect(isValidRow('currency', bad), isFalse, reason: '$bad');
    }
  });

  test('isValidId: a currency is three letters A to Z', () {
    expect(isValidId('currency', 'USD'), isTrue);
    for (final bad in ['usd', 'US', 'USDT', 'U1D', '']) {
      expect(isValidId('currency', bad), isFalse, reason: bad);
    }
    expect(isValidId('txn', 'anything-1'), isTrue);
  });

  test('booleans are written as 0 and 1', () {
    const a = AccountRow(
      id: 'a',
      name: 'n',
      type: 'cash',
      currency: 'PHP',
      openingBalanceMinor: 0,
      inTotal: true,
      archived: false,
      note: '',
      sort: 0,
      hlc: 1,
      hlcBy: '',
      deleted: false, //
    );
    final row = accountToRow(a);
    expect((row['in_total'], row['archived']), (1, 0));
  });

  test('isValidRow accepts a good row of each table', () {
    expect(isValidRow('account', accountRow()), isTrue);
    expect(isValidRow('category', categoryRow()), isTrue);
    expect(isValidRow('txn', txnRow()), isTrue);
    expect(isValidRow('txn', txnRow(kind: 'income')), isTrue);
    expect(
      isValidRow('txn', txnRow(kind: 'transfer', to: 'acc-2', toAmount: 5)),
      isTrue,
    );
    expect(isValidRow('device', deviceRow()), isTrue);
  });

  test('isValidRow rejects', () {
    final cases = <(String, Map<String, Object?>)>[
      ('budget', accountRow()),
      ('account', {...accountRow()}..remove('note')),
      ('account', {...accountRow(), 'extra': 1}),
      ('txn', {...txnRow(), 'amount_minor': '5'}),
      ('txn', txnRow(amount: -1)),
      ('account', {...accountRow(), 'in_total': 2}),
      ('txn', txnRow(kind: 'gift')),
      ('txn', {...txnRow(), 'date': '2026-1-5'}),
      ('txn', txnRow(kind: 'transfer', toAmount: 5)),
      ('txn', txnRow(toAmount: 5)),
      ('txn', txnRow(name: 'x' * 201)),
      ('txn', txnRow(kind: 'transfer', to: 'acc-2', toAmount: -1)),
    ];
    for (final (table, row) in cases) {
      expect(isValidRow(table, row), isFalse, reason: '$table $row');
    }
  });
}
