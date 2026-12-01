import 'dart:math';

import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:coinbree/sync/op.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

const tables = ['account', 'category', 'txn', 'device', 'currency'];

String word(Random r) => String.fromCharCodes(
  List.generate(1 + r.nextInt(6), (_) => 97 + r.nextInt(26)),
);

Map<String, Object?> randomRow(String table, Random r) => switch (table) {
  'account' => {
    'name': word(r), 'type': 'cash', 'currency': 'PHP',
    'opening_balance_minor': r.nextInt(1000), 'in_total': r.nextInt(2),
    'archived': r.nextInt(2), 'note': word(r), 'sort': r.nextInt(5), //
  },
  'category' => {
    'name': word(r), 'colour': '#00000${r.nextInt(10)}',
    'archived': r.nextInt(2), 'sort': r.nextInt(5), //
  },
  'txn' =>
    r.nextBool()
        ? {
            'kind': 'expense',
            'amount_minor': r.nextInt(100000),
            'name': word(r),
            'account_id': 'a${r.nextInt(3)}', 'to_account_id': null,
            'to_amount_minor': null, 'category_id': r.nextBool() ? null : 'c1',
            'date': '2026-11-${10 + r.nextInt(18)}',
            'created_at': r.nextInt(1000), //
          }
        : {
            'kind': 'transfer',
            'amount_minor': r.nextInt(100000),
            'name': word(r),
            'account_id': 'a${r.nextInt(3)}', 'to_account_id': 'a9',
            'to_amount_minor': r.nextInt(100000), 'category_id': null,
            'date': '2026-11-${10 + r.nextInt(18)}',
            'created_at': r.nextInt(1000), //
          },
  'currency' => {
    'rate': r.nextBool() ? '' : '${1 + r.nextInt(99)}.${r.nextInt(10)}',
    'main': r.nextInt(2),
  },
  _ => {'name': word(r), 'platform': r.nextBool() ? 'ios' : 'android'},
};

List<Op> generate(Random r) => List.generate(300, (_) {
  final table = tables[r.nextInt(tables.length)];
  return Op(
    table: table,
    id: table == 'currency'
        ? ['PHP', 'USD', 'EUR'][r.nextInt(3)]
        : 'id${r.nextInt(12)}',
    hlc: r.nextInt(10),
    by: ['', 'a', 'b'][r.nextInt(3)],
    row: randomRow(table, r),
    deleted: r.nextInt(5) == 0,
  );
});

Future<List<List<Map<String, Object?>>>> dump(AppDatabase db) async => [
  for (final t in tables)
    [
      for (final row
          in await db
              .customSelect(
                'SELECT * FROM $t ORDER BY ${t == 'currency' ? 'code' : 'id'}',
              )
              .get())
        row.data,
    ],
];

void main() {
  test('replicas converge whatever the order', () async {
    for (var seed = 1; seed <= 20; seed++) {
      final r = Random(seed);
      final ops = generate(r);
      final keys = <String, Set<String>>{};
      var ties = 0;
      for (final o in ops) {
        final s = keys.putIfAbsent(
          '${o.table}|${o.id}|${o.hlc}|${o.by}',
          () => {},
        );
        if (s.isNotEmpty && !s.contains(o.content)) ties++;
        s.add(o.content);
      }
      expect(
        ties,
        greaterThanOrEqualTo(10),
        reason: 'seed $seed has too few ties',
      );

      final dumps = <Object>[];
      for (var replica = 0; replica < 3; replica++) {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        final store = RowStore(db, HlcClock(nowMs: () => 0));
        final order = [...ops]..shuffle(r);
        for (final o in [...ops]..shuffle(r)) {
          if (r.nextInt(3) == 0) order.insert(r.nextInt(order.length + 1), o);
        }
        for (var i = 0; i < order.length;) {
          final n = 1 + r.nextInt(50);
          await store.applyOps(order.sublist(i, min(i + n, order.length)));
          i += n;
        }
        dumps.add(await dump(db));
        await db.close();
      }
      expect(dumps[1], dumps[0], reason: 'seed $seed');
      expect(dumps[2], dumps[0], reason: 'seed $seed');
    }
  });
}
