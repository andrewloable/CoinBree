import 'pmdb_fixture.dart';

/// The standard fixture: all invented.
class Std {
  Std(
    String path, {
    void Function(PmdbFixture f)? extra,
    Set<String> without = const {},
  }) {
    final f = PmdbFixture(path);
    final php = f.addCurrency(id: 'cPHP', code: 'PHP');
    final usd = f.addCurrency(id: 'cUSD', code: 'USD', changeRate: '56.25');
    f.addAccount(id: 'wallet', sqlId: 1, name: 'Wallet', currency: php);
    f.addAccount(
      id: 'bank',
      sqlId: 2,
      name: 'Bank',
      type: 'ICAccountType.CheckingAccount',
      currency: php,
    );
    f.addAccount(
      id: 'dollars',
      sqlId: 3,
      name: 'Dollars',
      type: 'ICAccountType.CheckingAccount',
      currency: usd,
    );
    f.addCategory(id: 'food', sqlId: 1, name: 'Food', parent: 'top');
    f.addCategory(id: 'lunch', sqlId: 2, name: 'Lunch', parent: 'food');
    f.addCategory(id: 'groc', sqlId: 3, name: 'Groceries', parent: 'top');
    var n = 0;
    void tx(
      String id,
      String account,
      List<(String id, String? amount, String? cat, String? linked)> splits, {
      String date = '2026-11-10',
    }) {
      if (without.contains(id)) return;
      n++;
      f.addTransaction(
        id: id,
        sqlId: n,
        account: account,
        date: date,
        name: 'name $id',
        index: n,
      );
      for (final (i, s) in splits.indexed) {
        f.addSplit(
          id: s.$1,
          sqlId: n * 10 + i,
          transaction: id,
          index: i,
          amount: s.$2,
          category: s.$3,
          linkedSplit: s.$4,
        );
      }
    }

    tx('t1', 'wallet', [('s1', '-250', 'groc', null)], date: '2026-11-01');
    tx('t2', 'wallet', [('s2', '1234.5', null, null)]);
    tx('t3', 'wallet', [('s3', '-19.99', null, null)]);
    tx('t4', 'wallet', [('s4', '0', 'food', null)]);
    tx('t5', 'wallet', [
      ('s5a', '-100', 'food', null),
      ('s5b', '-50', 'lunch', null),
    ]);
    tx('tA', 'wallet', [('sA', '-100', null, 'sB')]);
    tx('tB', 'bank', [('sB', '100', null, 'sA')]);
    tx('tC', 'wallet', [('sC', '-560', null, 'sD')]);
    tx('tD', 'dollars', [('sD', '10', null, 'sC')]);
    tx('tE', 'wallet', [('sE', '-30', null, 'sMissing')], date: '2026-11-20');
    f.addSplit(id: 'sO', sqlId: 999, transaction: 'nope', amount: '-1');
    extra?.call(f);
    f.close();
  }
}
