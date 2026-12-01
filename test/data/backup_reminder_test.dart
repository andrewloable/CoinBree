import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/backup_reminder.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/data/settings_store.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

const day = 86400000;

void main() {
  group('shouldRemind', () {
    final now = DateTime.utc(2026, 12, 1).millisecondsSinceEpoch;

    bool remind({
      int? lastBackup,
      int? snoozedUntil,
      int? oldestTxn,
      int latestChange = 0,
    }) => shouldRemind(
      nowMs: now,
      lastBackupMs: lastBackup,
      snoozedUntilMs: snoozedUntil,
      oldestTxnMs: oldestTxn,
      latestChangeHlc: latestChange,
    );

    test('no transactions: never', () {
      expect(remind(), isFalse);
      expect(
        remind(lastBackup: now - 400 * day, latestChange: now * 1000),
        isFalse,
      );
    });

    test('never backed up', () {
      expect(remind(oldestTxn: now - 13 * day), isFalse);
      expect(remind(oldestTxn: now - 15 * day), isTrue);
    });

    test('backed up before', () {
      final old = now - 100 * day;
      int changedAfter(int backup) => (backup + day) * 1000;
      final b29 = now - 29 * day, b31 = now - 31 * day;
      expect(
        remind(
          lastBackup: b29,
          oldestTxn: old,
          latestChange: changedAfter(b29),
        ),
        isFalse,
      );
      expect(
        remind(
          lastBackup: b31,
          oldestTxn: old,
          latestChange: changedAfter(b31),
        ),
        isTrue,
      );
      expect(
        remind(
          lastBackup: b31,
          oldestTxn: old,
          latestChange: (b31 - day) * 1000,
        ),
        isFalse,
      );
    });

    test('snoozed until tomorrow: no', () {
      expect(
        remind(oldestTxn: now - 15 * day, snoozedUntil: now + day),
        isFalse,
      );
    });

    test('snooze ended yesterday: yes', () {
      expect(
        remind(oldestTxn: now - 15 * day, snoozedUntil: now - day),
        isTrue,
      );
    });
  });

  group('BackupReminder', () {
    late AppDatabase db;
    late SettingsStore settings;
    late RowStore store;
    late AccountRepository accounts;
    late TxnRepository txns;
    late BackupReminder reminder;
    late String cash;
    var now = 0;

    setUp(() async {
      now = DateTime.utc(2026, 11, 1).millisecondsSinceEpoch;
      db = AppDatabase.forTesting(NativeDatabase.memory());
      settings = SettingsStore(db);
      store = RowStore(db, HlcClock(nowMs: () => now));
      await store.init();
      accounts = AccountRepository(db, store);
      txns = TxnRepository(db, store, accounts, nowMs: () => now);
      reminder = BackupReminder(db, settings, nowMs: () => now);
      cash = await accounts.create(
        name: 'Cash',
        type: AccountType.cash,
        currency: 'PHP',
      );
    });
    tearDown(() => db.close());

    Future<String> add() => txns.addEntry(
      kind: TxnKind.expense,
      amountMinor: 100,
      accountId: cash,
      date: '2026-11-01',
    );

    test('due follows the rule from stored data', () async {
      await add();
      now += 20 * day;
      expect(await reminder.due(), isTrue);
    });

    test('nothing is due right after the first entry', () async {
      await add();
      expect(await reminder.due(), isFalse);
    });

    test('recordBackup stores the time and stops the reminder', () async {
      await add();
      now += 20 * day;
      await reminder.recordBackup();
      expect(await settings.get('last_backup_at'), '$now');
      expect(await reminder.due(), isFalse);
    });

    test('a change after a backup makes it due again after 30 days', () async {
      await add();
      now += 20 * day;
      await reminder.recordBackup();
      now += 31 * day;
      expect(await reminder.due(), isFalse, reason: 'nothing changed');
      now += day;
      await add();
      expect(await reminder.due(), isTrue);
    });

    test('a rate typed in after a backup counts as a change', () async {
      await add();
      now += 20 * day;
      await reminder.recordBackup();
      now += 31 * day;
      expect(await reminder.due(), isFalse);
      await store.writeLocal([
        const LocalChange(
          table: 'currency',
          id: 'USD',
          row: {'rate': '56.25', 'main': 0},
        ),
      ]);
      expect(await reminder.due(), isTrue);
    });

    test('snooze hides it for 7 days', () async {
      await add();
      now += 20 * day;
      await reminder.snooze();
      now += 6 * day;
      expect(await reminder.due(), isFalse);
      now += 2 * day;
      expect(await reminder.due(), isTrue);
    });

    test('deleted transactions do not count as having data', () async {
      final id = await add();
      await txns.delete(id);
      now += 20 * day;
      expect(await reminder.due(), isFalse);
    });

    test("the reminder's values are local", () async {
      await add();
      store.deviceId = 'dev-a';
      Future<List<Object?>> synced() async => [
        for (final t in ['account', 'category', 'txn', 'device'])
          ...await db
              .customSelect('SELECT * FROM $t')
              .get()
              .then((r) => [for (final x in r) x.data]),
        ...(await db.select(db.outbox).get()).map((r) => r.ops),
      ];
      final before = await synced();
      now += 20 * day;
      await reminder.snooze();
      await reminder.recordBackup();
      expect(await synced(), before);
      final keys = [for (final r in await db.select(db.settings).get()) r.key];
      expect(keys, containsAll(['last_backup_at', 'backup_snoozed_until']));
    });
  });
}
