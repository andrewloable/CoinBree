import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/day_totals.dart';
import 'package:coinbree/data/txn_queries.dart';
import 'package:flutter_test/flutter_test.dart';

var _n = 0;

TxnItem item(String kind, int amount, String currency, String date) => TxnItem(
  row: TxnRow(
    id: 'id${_n++}',
    kind: kind,
    amountMinor: amount,
    name: 'x',
    accountId: 'a',
    toAccountId: kind == 'transfer' ? 'b' : null,
    date: date,
    createdAt: 0,
    hlc: 0,
    hlcBy: '',
    deleted: false,
  ),
  accountName: 'A',
  currency: currency,
);

void main() {
  test('one expense is a negative net', () {
    expect(dayTotals([item('expense', 500, 'USD', '2026-06-01')]), {
      '2026-06-01': [(currency: 'USD', netMinor: -500)],
    });
  });

  test('income minus spending on the same day', () {
    expect(
      dayTotals([
        item('income', 1000, 'USD', '2026-06-01'),
        item('expense', 300, 'USD', '2026-06-01'),
      ]),
      {
        '2026-06-01': [(currency: 'USD', netMinor: 700)],
      },
    );
  });

  test('each currency on its own, in alphabetical order', () {
    expect(
      dayTotals([
        item('expense', 200, 'USD', '2026-06-01'),
        item('income', 900, 'EUR', '2026-06-01'),
      ]),
      {
        '2026-06-01': [
          (currency: 'EUR', netMinor: 900),
          (currency: 'USD', netMinor: -200),
        ],
      },
    );
  });

  test('a day with only a transfer has no total', () {
    expect(dayTotals([item('transfer', 500, 'USD', '2026-06-02')]), {
      '2026-06-02': <({String currency, int netMinor})>[],
    });
  });

  test('days are kept apart', () {
    final t = dayTotals([
      item('expense', 100, 'USD', '2026-06-02'),
      item('expense', 300, 'USD', '2026-06-01'),
    ]);
    expect(t['2026-06-02'], [(currency: 'USD', netMinor: -100)]);
    expect(t['2026-06-01'], [(currency: 'USD', netMinor: -300)]);
  });

  test('a last day that may be cut off has no entry yet', () {
    final items = [
      item('expense', 100, 'USD', '2026-06-02'),
      item('expense', 300, 'USD', '2026-06-01'),
    ];
    final t = dayTotals(items, lastDayMayBeCut: true);
    expect(t.keys, ['2026-06-02']);
    expect(dayTotals(items).keys, ['2026-06-02', '2026-06-01']);
  });
}
