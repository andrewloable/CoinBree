import 'dart:convert';
import 'dart:typed_data';

import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/backup_file.dart';
import 'package:coinbree/data/backup_restore.dart';
import 'package:coinbree/data/category_repository.dart';
import 'package:coinbree/data/row_codec.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:coinbree/sync/op.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// One device's database and repositories, on its own clock.
final class Device {
  Device(int startMs) : db = AppDatabase.forTesting(NativeDatabase.memory()) {
    var now = startMs;
    store = RowStore(db, HlcClock(nowMs: () => now++));
    accounts = AccountRepository(db, store);
    categories = CategoryRepository(db, store);
    txns = TxnRepository(db, store, accounts);
    restore = BackupRestore(store);
  }

  final AppDatabase db;
  late final RowStore store;
  late final AccountRepository accounts;
  late final CategoryRepository categories;
  late final TxnRepository txns;
  late final BackupRestore restore;

  Future<void> init() => store.init();

  Future<Uint8List> backup() =>
      buildBackup(store, now: DateTime.utc(2026, 12, 1));

  Future<List<Map<String, Object?>>> dump() async => [
    for (final t in backupTables.toList()..sort())
      for (final r
          in await db
              .customSelect('SELECT * FROM $t ORDER BY ${keyColumn(t)}')
              .get())
        {'table': t, ...r.data},
  ];

  Future<Map<String, int>> balances() async => {
    for (final a in await accounts.watchAll().first) a.id: a.balanceMinor,
  };

  Future<int> outboxOps() async {
    var n = 0;
    for (final r in await db.select(db.outbox).get()) {
      final ops = jsonDecode(r.ops) as List<Object?>;
      expect(ops.length, lessThanOrEqualTo(maxOpsPerEntry));
      n += ops.length;
    }
    return n;
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Device one, two;
  late String firstTxn;

  /// 3 accounts, 12 categories and 40 transactions, with a transfer
  /// between currencies and deleted rows of each kind.
  Future<void> fill(Device d) async {
    final cash = await d.accounts.create(
      name: 'Cash',
      type: AccountType.cash,
      currency: 'PHP',
      openingBalanceMinor: 500000,
    );
    final bank = await d.accounts.create(
      name: 'Bank',
      type: AccountType.bank,
      currency: 'PHP',
    );
    final usd = await d.accounts.create(
      name: 'Dollars',
      type: AccountType.bank,
      currency: 'USD',
    );
    final cats = [
      for (var i = 0; i < 12; i++) await d.categories.create(name: 'Cat $i'),
    ];
    final ids = <String>[];
    for (var i = 0; i < 37; i++) {
      ids.add(
        await d.txns.addEntry(
          kind: i.isEven ? TxnKind.expense : TxnKind.income,
          amountMinor: 1000 + i,
          accountId: i % 3 == 0 ? bank : cash,
          name: 'Entry $i',
          categoryId: cats[i % 12],
          date: '2026-11-${(i % 28 + 1).toString().padLeft(2, '0')}',
        ),
      );
    }
    ids.add(
      await d.txns.addTransfer(
        amountMinor: 56000,
        fromAccountId: cash,
        toAccountId: usd,
        toAmountMinor: 1000,
        date: '2026-11-20',
      ),
    );
    ids.add(
      await d.txns.addTransfer(
        amountMinor: 2000,
        fromAccountId: cash,
        toAccountId: bank,
        date: '2026-11-21',
      ),
    );
    ids.add(
      await d.txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: 999,
        accountId: cash,
        name: 'Removed',
        date: '2026-11-22',
      ),
    );
    await d.txns.delete(ids.last);
    await d.categories.delete(cats.last);
    firstTxn = ids.first;
  }

  setUp(() async {
    one = Device(1795852800000);
    two = Device(1795852800000 + 3600000);
    await one.init();
    await two.init();
    await fill(one);
  });
  tearDown(() async {
    await one.db.close();
    await two.db.close();
  });

  test('a backup restored into an empty install restores everything', () async {
    final r = await two.restore.run(await one.backup());
    expect((r.accounts, r.categories, r.transactions), (3, 11, 39));
    expect(await two.dump(), await one.dump());
    expect(await two.balances(), await one.balances());
  });

  test('restoring the same backup twice changes nothing', () async {
    final file = await one.backup();
    await two.restore.run(file);
    final after = await two.dump();
    final again = await two.restore.run(file);
    expect(again.willChange, 0);
    expect(again.unchanged, 55);
    expect(await two.dump(), after);
  });

  test(
    'restoring a backup into the database it came from changes nothing',
    () async {
      final before = await one.dump();
      final r = await one.restore.run(await one.backup());
      expect(r.willChange, 0);
      expect(await one.dump(), before);
    },
  );

  test('an old backup does not undo newer changes', () async {
    final file = await one.backup();
    await one.txns.update(firstTxn, amountMinor: 7777, name: 'Edited');
    final added = await one.txns.addEntry(
      kind: TxnKind.expense,
      amountMinor: 1,
      accountId: (await one.accounts.watchAll().first).first.id,
      name: 'Later',
      date: '2026-11-30',
    );
    await one.restore.run(file);
    final edited = (await one.txns.byId(firstTxn))!;
    expect((edited.amountMinor, edited.name), (7777, 'Edited'));
    expect((await one.txns.byId(added))!.deleted, isFalse);
  });

  test('a newer deletion wins over an old backup', () async {
    final file = await one.backup();
    await one.txns.delete(firstTxn);
    await one.restore.run(file);
    expect((await one.txns.byId(firstTxn))!.deleted, isTrue);
  });

  test('preview writes nothing and predicts the run', () async {
    final file = await one.backup();
    final p = await two.restore.preview(file);
    expect(await two.dump(), isEmpty);
    final r = await two.restore.run(file);
    expect(p.willChange, r.willChange);
    expect(p.willChange, 55);
    expect(p.unchanged, 0);
  });

  test('the summary counts rows per table and reports skipped ones', () async {
    final json =
        jsonDecode(utf8.decode(await one.backup())) as Map<String, Object?>;
    final ops = json['ops']! as List<Object?>;
    ops.add({'table': 'device', 'id': 'd', 'hlc': 1, 'by': 'x', 'row': {}});
    ops.add('not an operation');
    final file = Uint8List.fromList(utf8.encode(jsonEncode(json)));
    final p = await two.restore.preview(file);
    expect((p.accounts, p.categories, p.transactions), (3, 11, 39));
    expect(p.skipped, 2);
    expect(p.created, DateTime.utc(2026, 12, 1));
  });

  test('a restore on a linked device is published', () async {
    two.store.deviceId = 'dev-two';
    final r = await two.restore.run(await one.backup());
    expect(await two.outboxOps(), r.willChange);
    expect(r.willChange, 55);
  });

  test('a restore on an unlinked device publishes nothing', () async {
    await two.restore.run(await one.backup());
    expect(await two.outboxOps(), 0);
  });

  test('a file that is not a backup changes nothing', () async {
    final before = await one.dump();
    await expectLater(
      one.restore.run(Uint8List.fromList(utf8.encode('{}'))),
      throwsA(isA<BackupFormatError>()),
    );
    await expectLater(
      one.restore.preview(Uint8List.fromList([0xff])),
      throwsA(isA<BackupFormatError>()),
    );
    expect(await one.dump(), before);
  });

  test('restore is one transaction', () async {
    await two.db.customStatement(
      "CREATE TRIGGER boom BEFORE INSERT ON txn WHEN NEW.id = '$firstTxn' "
      "BEGIN SELECT RAISE(ABORT, 'boom'); END",
    );
    await expectLater(two.restore.run(await one.backup()), throwsA(anything));
    expect(await two.dump(), isEmpty);
  });
}
