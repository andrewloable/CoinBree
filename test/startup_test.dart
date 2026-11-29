import 'dart:io';

import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/security/backup_exclusion.dart';
import 'package:coinbree/security/secret_store.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/sync/op.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_secret_store.dart';
import 'support/rows.dart';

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
}
