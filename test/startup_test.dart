import 'dart:io';

import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/backup_file.dart';
import 'package:coinbree/security/backup_exclusion.dart';
import 'package:coinbree/security/lock_controller.dart';
import 'package:coinbree/security/migrating_secret_store.dart';
import 'package:coinbree/security/secret_store.dart';
import 'package:coinbree/startup.dart';

import 'dart:async';
import 'dart:convert';

import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/sync/op.dart';
import 'package:coinbree/sync/p2p_port.dart';
import 'package:coinbree/sync/sync_key.dart';
import 'package:coinbree/sync/sync_status.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_device_auth.dart';
import 'support/memory_secret_store.dart';
import 'support/rows.dart';
import 'support/rpc_p2p_port.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late MemorySecretStore secrets;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('coinbree-start-');
    secrets = MemorySecretStore();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<AppServices> start() => startApp(secrets: secrets, folder: tmp.path);

  var factoryCalls = 0;
  Future<P2pPort> fakePort() async {
    factoryCalls++;
    return RpcP2pPort(FakeBareWorklet(hub: FakeSwarmHub()));
  }

  Future<AppServices> startWith(Future<P2pPort> Function() factory) =>
      startApp(secrets: secrets, folder: tmp.path, portFactory: factory);

  Future<void> until(bool Function() ok) async {
    final w = Stopwatch()..start();
    while (!ok()) {
      if (w.elapsed > const Duration(seconds: 3)) {
        throw TimeoutException('condition not met');
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  group('sync at start-up', () {
    setUp(() => factoryCalls = 0);

    test('a device with no key does not start the runtime', () async {
      final s = await startWith(fakePort);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(factoryCalls, 0);
      expect(s.engine.status.value.state, SyncState.notLinked);
      await s.dispose();
    });

    test('a device with a key starts the engine', () async {
      secrets.values[syncKeyName] = SyncKey.generate().compact;
      final s = await startWith(fakePort);
      await until(() => s.engine.deviceId != null);
      expect(factoryCalls, 1);
      await s.dispose();
    });

    test('startApp returns before the runtime is ready', () async {
      secrets.values[syncKeyName] = SyncKey.generate().compact;
      final gate = Completer<P2pPort>();
      final s = await startWith(() => gate.future);
      expect(s.engine.deviceId, isNull);
      gate.complete(RpcP2pPort(FakeBareWorklet(hub: FakeSwarmHub())));
      await until(() => s.engine.deviceId != null);
      await s.dispose();
    });

    test('a save on a linked device is flushed to the log', () async {
      secrets.values[syncKeyName] = SyncKey.generate().compact;
      final s = await startWith(fakePort);
      await until(() => s.engine.deviceId != null);
      final before = s.engine.ownLog!.length;
      final acc = await s.accounts.create(
        name: 'Cash',
        type: AccountType.cash,
        currency: 'PHP',
      );
      await s.txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: 100,
        accountId: acc,
        date: '2026-11-28',
      );
      await until(() => s.engine.ownLog!.length >= before + 2);
      expect(await s.store.outboxCount(), 0);
      await s.dispose();
    });

    test('dispose stops the engine', () async {
      secrets.values[syncKeyName] = SyncKey.generate().compact;
      final s = await startWith(fakePort);
      await until(() => s.engine.deviceId != null);
      await s.dispose();
      expect(s.engine.deviceId, isNull);
    });
  });

  Matcher failsWith(StartProblem p) =>
      throwsA(isA<StartFailure>().having((e) => e.problem, 'problem', p));

  test('a first start gives working services', () async {
    final s = await start();
    await s.accounts.create(
      name: 'Cash',
      type: AccountType.cash,
      currency: 'PHP',
    );
    expect((await s.accounts.watchAll().first).single.name, 'Cash');
    await s.dispose();
  });

  test('a second start sees the same data', () async {
    var s = await start();
    await s.accounts.create(
      name: 'Cash',
      type: AccountType.cash,
      currency: 'PHP',
    );
    await s.dispose();
    s = await start();
    expect((await s.accounts.watchAll().first).single.name, 'Cash');
    await s.dispose();
  });

  test('a start fills blank categories from names', () async {
    var s = await start();
    final cash = await s.accounts.create(
      name: 'Cash',
      type: AccountType.cash,
      currency: 'PHP',
    );
    final groceries = await s.categories.create(name: 'Groceries');
    Future<String> kcc(String? category) => s.txns.addEntry(
      kind: TxnKind.expense,
      amountMinor: 100,
      accountId: cash,
      name: 'KCC',
      categoryId: category,
      date: '2026-11-02',
    );
    await kcc(groceries);
    final blank = await kcc(null);
    await s.dispose();
    s = await start();
    expect((await s.txns.byId(blank))!.categoryId, groceries);
    await s.dispose();
  });

  test('a failed category fill does not stop the start', () async {
    var s = await start();
    final cash = await s.accounts.create(
      name: 'Cash',
      type: AccountType.cash,
      currency: 'PHP',
    );
    final groceries = await s.categories.create(name: 'Groceries');
    for (final category in [groceries, null]) {
      await s.txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: 100,
        accountId: cash,
        name: 'KCC',
        categoryId: category,
        date: '2026-11-02',
      );
    }
    for (final on in ['INSERT', 'UPDATE']) {
      await s.db.customStatement(
        "CREATE TRIGGER no_$on BEFORE $on ON txn BEGIN SELECT RAISE(ABORT, 'no'); END",
      );
    }
    await s.dispose();
    s = await start();
    expect(await s.categoryFill.proposals(), hasLength(1));
    await s.dispose();
  });

  test('the clock starts above what is stored', () async {
    const far = 8000000000000000000;
    var s = await start();
    await s.store.applyOps([
      Op(table: 'account', id: 'a', hlc: far, by: 'x', row: accountRow()),
    ]);
    await s.dispose();
    s = await start();
    expect(s.clock.last, greaterThanOrEqualTo(far));
    await s.dispose();
  });

  test('a linked device gets its device ID back at start', () async {
    var s = await start();
    await s.settings.set('own_device_id', 'd' * 64);
    await s.dispose();
    s = await start();
    expect(s.store.deviceId, isNull, reason: 'no sync key yet');
    await s.dispose();
    secrets.values[syncKeyName] = 'any stored key';
    s = await start();
    expect(s.store.deviceId, 'd' * 64);
    await s.dispose();
  });

  test('a missing key is reported', () async {
    await (await start()).dispose();
    secrets.values.remove(dbKeyName);
    await expectLater(start(), failsWith(StartProblem.keyMissing));
  });

  test('a wrong key is reported', () async {
    await (await start()).dispose();
    secrets.values[dbKeyName] = 'ab' * 32;
    await expectLater(start(), failsWith(StartProblem.keyWrong));
  });

  test('a build without encryption is reported', () async {
    await expectLater(
      startApp(
        secrets: secrets,
        folder: tmp.path,
        openDatabase: ({required secrets, required folder}) =>
            throw const DatabaseNotEncrypted(),
      ),
      failsWith(StartProblem.notEncrypted),
    );
  });

  test('the app starts locked when the device can authenticate', () async {
    final s = await startApp(
      secrets: secrets,
      folder: tmp.path,
      auth: FakeDeviceAuth(),
    );
    expect((s.lock.mode, s.lock.locked), (LockMode.device, true));
    await s.dispose();
  });

  test('a leftover export is removed at start', () async {
    final left = File('${tmp.path}/export/coinbree-backup-2026-11-30.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('{}');
    final s = await start();
    expect(left.existsSync(), isFalse);
    expect(Directory('${tmp.path}/export').existsSync(), isFalse);
    expect(await s.reminder.due(), isFalse);
    expect(
      (await s.restore.preview(
        await buildBackup(s.store, now: DateTime.utc(2026, 12)),
      )).willChange,
      0,
    );
    await s.dispose();
  });

  test('the app chooses its secret store for the platform', () async {
    // The test platform is not Linux: the secure store, never probed.
    final c = await chooseAppSecretStore(tmp.path);
    expect(c.inFile, isFalse);
    expect(c.store, isA<MigratingSecretStore>());
    final s = await startApp(
      secrets: secrets,
      folder: tmp.path,
      secretsInFile: true,
    );
    expect(s.secretsInFile, isTrue);
    await s.dispose();
    final plain = await start();
    expect(plain.secretsInFile, isFalse);
    await plain.dispose();
  });

  test('dispose closes the database', () async {
    final s = await start();
    await s.dispose();
    await expectLater(s.db.customSelect('SELECT 1').get(), throwsA(anything));
  });

  test('on iOS the data folder is flagged', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(storageChannel, (c) async {
      calls.add(c);
      return null;
    });
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(storageChannel, null);
    });
    final s = await start();
    await s.dispose();
    expect(calls.single.method, 'setExcludedFromBackup');
    expect(calls.single.arguments, tmp.path);
  });

  test('a failed backup exclusion on iOS stops the start', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await expectLater(start(), throwsStateError);
  });

  test('a leftover import copy is removed at start', () async {
    final leftover = File('${tmp.path}/import.tmp')
      ..writeAsStringSync('plain data');
    final s = await start();
    expect(leftover.existsSync(), isFalse);
    expect(s.importer, isNotNull);
    await s.dispose();
  });

  group('one running copy on desktop', () {
    final held = <Process>[];
    tearDown(() async {
      for (final p in held) {
        p.kill();
        await p.exitCode;
      }
      held.clear();
    });

    test(
      'on a desktop the first claim is granted and creates the lock file',
      () async {
        final c = await claimDesktopInstance(
          folder: tmp.path,
          platform: TargetPlatform.macOS,
        );
        expect(c.granted, isTrue);
        expect(File('${tmp.path}/instance.lock').existsSync(), isTrue);
        await c.lock?.close();
      },
    );

    test('on a desktop a second process is refused', () async {
      final p = await Process.start('dart', [
        '--packages=test/support/no_packages.json',
        'test/support/hold_instance.dart',
        '${tmp.path}/instance.lock',
      ]);
      held.add(p);
      final line = await p.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first
          .timeout(const Duration(seconds: 60));
      expect(line, 'held');
      for (final platform in [
        TargetPlatform.macOS,
        TargetPlatform.windows,
        TargetPlatform.linux,
      ]) {
        final c = await claimDesktopInstance(
          folder: tmp.path,
          platform: platform,
        );
        expect(c.granted, isFalse, reason: '$platform');
      }
    });

    test('on a phone the claim is always granted and makes no file', () async {
      for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
        final c = await claimDesktopInstance(
          folder: tmp.path,
          platform: platform,
        );
        expect((c.granted, c.lock), (true, null));
      }
      expect(File('${tmp.path}/instance.lock').existsSync(), isFalse);
    });
  });
}
