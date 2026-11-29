import 'dart:io';
import 'dart:math';

import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/database_opener.dart';
import 'package:coinbree/security/secret_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_secret_store.dart';

final hex64 = RegExp(r'^[0-9a-f]{64}$');

void main() {
  late Directory tmp;
  late MemorySecretStore secrets;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('coinbree-open-');
    secrets = MemorySecretStore();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  String dbFile([String? folder]) => '${folder ?? tmp.path}/coinbree.db';

  Future<void> openAndClose([String? folder]) async {
    final db = await openAppDatabase(
      secrets: secrets,
      folder: folder ?? tmp.path,
    );
    await db.close();
  }

  test('first run creates a key and a database', () async {
    await openAndClose();
    expect(secrets.values[dbKeyName], matches(hex64));
    expect(File(dbFile()).existsSync(), isTrue);
  });

  test('the folder is created when missing', () async {
    final folder = '${tmp.path}/a/b';
    await openAndClose(folder);
    expect(File(dbFile(folder)).existsSync(), isTrue);
  });

  test('a second start opens the same data', () async {
    var db = await openAppDatabase(secrets: secrets, folder: tmp.path);
    await db.into(db.settings).insert(const SettingRow(key: 'k', value: 'v'));
    await db.close();
    final key = secrets.values[dbKeyName];
    db = await openAppDatabase(secrets: secrets, folder: tmp.path);
    expect((await db.select(db.settings).getSingle()).value, 'v');
    await db.close();
    expect(secrets.values[dbKeyName], key);
  });

  test('a leftover key with no database is discarded', () async {
    final old = 'ab' * 32;
    secrets.values.addAll({
      dbKeyName: old,
      syncKeyName: 'some key',
      passwordHashName: 'some hash',
    });
    await openAndClose();
    expect(secrets.values[dbKeyName], allOf(matches(hex64), isNot(old)));
    expect(secrets.values.containsKey(syncKeyName), isFalse);
    expect(secrets.values.containsKey(passwordHashName), isFalse);
  });

  test('a database with no key is not opened and not deleted', () async {
    await openAndClose();
    final length = File(dbFile()).lengthSync();
    secrets.values.remove(dbKeyName);
    await expectLater(
      openAppDatabase(secrets: secrets, folder: tmp.path),
      throwsA(isA<DatabaseKeyMissing>()),
    );
    expect(File(dbFile()).lengthSync(), length);
  });

  test('a database with the wrong key is not opened and not deleted', () async {
    await openAndClose();
    secrets.values[dbKeyName] = 'cd' * 32;
    await expectLater(
      openAppDatabase(secrets: secrets, folder: tmp.path),
      throwsA(isA<DatabaseKeyError>()),
    );
    expect(File(dbFile()).existsSync(), isTrue);
  });

  test('a malformed key counts as missing', () async {
    secrets.values[dbKeyName] = 'xyz';
    await openAndClose();
    expect(secrets.values[dbKeyName], matches(hex64));
    secrets.values[dbKeyName] = 'xyz';
    await expectLater(
      openAppDatabase(secrets: secrets, folder: tmp.path),
      throwsA(isA<DatabaseKeyMissing>()),
    );
  });

  test('the key comes from the given random', () async {
    final a = '${tmp.path}/a';
    final b = '${tmp.path}/b';
    final sa = MemorySecretStore();
    final sb = MemorySecretStore();
    await (await openAppDatabase(
      secrets: sa,
      folder: a,
      random: Random(7),
    )).close();
    await (await openAppDatabase(
      secrets: sb,
      folder: b,
      random: Random(7),
    )).close();
    expect(sa.values[dbKeyName], sb.values[dbKeyName]);
  });
}
