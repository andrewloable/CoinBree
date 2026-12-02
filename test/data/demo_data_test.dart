import 'package:coinbree/data/demo_data.dart';
import 'package:coinbree/startup.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_app.dart';

const today = '2026-12-01';

void main() {
  final opened = <AppServices>[];
  tearDown(() async {
    for (final s in opened) {
      await closeTestServices(s);
    }
    opened.clear();
  });

  Future<AppServices> fresh() async {
    final s = await testServices(firstRun: true);
    opened.add(s);
    return s;
  }

  Future<List<Map<String, Object?>>> txns(AppServices s) async => [
    for (final r
        in await s.db
            .customSelect(
              'SELECT t.kind, t.amount_minor, t.to_amount_minor, t.name, t.date, '
              'a.name AS acc, b.name AS to_acc, a.currency AS cur, '
              'b.currency AS to_cur FROM txn t JOIN account a ON a.id = t.account_id '
              'LEFT JOIN account b ON b.id = t.to_account_id '
              'ORDER BY t.date, t.name, t.amount_minor, t.kind',
            )
            .get())
      r.data,
  ];

  test('an empty database is filled', () async {
    final s = await fresh();
    await seedDemoData(s, today: today);
    final accounts = await s.accounts.watchAll().first;
    expect(accounts.map((a) => (a.name, a.currency)).toSet(), {
      ('Wallet', 'USD'),
      ('Everyday', 'USD'),
      ('Travel fund', 'EUR'),
    });
    expect((await s.categories.watchAll().first).length, 10);
    expect((await txns(s)).length, inInclusiveRange(100, 140));
  });

  test('seeding is deterministic', () async {
    final a = await fresh(), b = await fresh();
    await seedDemoData(a, today: today);
    await seedDemoData(b, today: today);
    expect(await txns(a), await txns(b));
  });

  test('a database that already has an account is left alone', () async {
    final s = await testServices();
    opened.add(s);
    await seedDemoData(s, today: today);
    expect((await s.accounts.watchAll().first).map((a) => a.name), ['Cash']);
    expect(await txns(s), isEmpty);
  });

  test('seeds beside an existing account when asked', () async {
    final s = await testServices();
    opened.add(s);
    await s.categories.seedStarter();
    await seedDemoData(s, today: today, evenWithAccounts: true);
    expect((await s.accounts.watchAll().first).map((a) => a.name).toSet(), {
      'Cash',
      'Wallet',
      'Everyday',
      'Travel fund',
    });
    expect((await txns(s)).length, greaterThan(100));
    final names = [for (final c in await s.categories.watchAll().first) c.name];
    expect(names.toSet().length, names.length);
  });

  test('every transaction is within the 90 days before today', () async {
    final s = await fresh();
    await seedDemoData(s, today: today);
    for (final t in await txns(s)) {
      final d = t['date']! as String;
      expect(
        d.compareTo('2026-09-03') >= 0 && d.compareTo(today) <= 0,
        isTrue,
        reason: d,
      );
    }
  });

  test('balances are plausible', () async {
    final s = await fresh();
    await seedDemoData(s, today: today);
    for (final a in await s.accounts.watchAll().first) {
      expect(a.balanceMinor, greaterThanOrEqualTo(0), reason: a.name);
    }
  });

  test('nothing looks like a real identity', () async {
    final s = await fresh();
    await seedDemoData(s, today: today);
    final names = [
      for (final a in await s.accounts.watchAll().first) a.name,
      for (final t in await txns(s)) t['name']! as String,
    ];
    for (final n in names) {
      expect(n, isNot(matches(RegExp(r'\d{6}'))));
      expect(n, isNot(contains('@')));
      for (final w in n.split(' ').where((w) => w.isNotEmpty)) {
        expect(demoWords, contains(w), reason: n);
      }
    }
  });

  test('there is at least one transfer between two currencies', () async {
    final s = await fresh();
    await seedDemoData(s, today: today);
    final cross = (await txns(s))
        .where((t) => t['kind'] == 'transfer' && t['cur'] != t['to_cur']);
    expect(cross, isNotEmpty);
  });
}
