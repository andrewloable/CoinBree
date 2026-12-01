import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/row_codec.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/security/local_password.dart';
import 'package:coinbree/security/secret_store.dart';
import 'package:coinbree/security/sodium_loader.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_secret_store.dart';
import '../support/rows.dart';

void main() {
  late MemorySecretStore secrets;
  late LocalPassword password;

  setUp(() async {
    secrets = MemorySecretStore();
    password = LocalPassword(secrets, await loadSodium());
  });

  test('problem', () {
    expect(LocalPassword.problem('a' * 5), 'Use at least 6 characters.');
    expect(LocalPassword.problem('a' * 6), isNull);
    expect(LocalPassword.problem('a' * 128), isNull);
    expect(LocalPassword.problem('a' * 129), 'Use at most 128 characters.');
  });

  test('no password is set at first', () async {
    expect(await password.isSet(), isFalse);
  });

  test('set then verify', () async {
    await password.set('correct horse');
    expect(await password.isSet(), isTrue);
    expect(await password.verify('correct horse'), isTrue);
    expect(await password.verify('wrong horse'), isFalse);
    expect(await password.verify('correct horse '), isFalse);
  });

  test('set rejects a short password and stores nothing', () async {
    await expectLater(password.set('short'), throwsArgumentError);
    expect(secrets.values.containsKey(passwordHashName), isFalse);
  });

  test('only a hash is stored', () async {
    await password.set('correct horse');
    final stored = secrets.values[passwordHashName]!;
    expect(stored, startsWith(r'$argon2id$'));
    expect(stored.contains('correct horse'), isFalse);
  });

  test('two sets of the same password store different hashes', () async {
    await password.set('correct horse');
    final first = secrets.values[passwordHashName];
    await password.set('correct horse');
    expect(secrets.values[passwordHashName], isNot(first));
  });

  test('verify is false when nothing is set or the value is damaged', () async {
    expect(await password.verify('correct horse'), isFalse);
    secrets.values[passwordHashName] = 'garbage';
    expect(await password.verify('correct horse'), isFalse);
  });

  test('clear removes the hash', () async {
    await password.set('correct horse');
    await password.clear();
    expect(await password.isSet(), isFalse);
  });

  test('the password is nowhere else', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final store = RowStore(db, HlcClock(nowMs: () => 1000))..deviceId = 'd';
    await store.writeLocal([
      LocalChange(table: 'txn', id: 't1', row: txnRow()),
    ]);
    await store.outboxCount();
    final printed = <String?>[];
    final original = debugPrint;
    debugPrint = (String? m, {int? wrapWidth}) => printed.add(m);
    addTearDown(() => debugPrint = original);
    const secret = 'secret-pass-7391';
    await password.set(secret);
    for (var i = 0; i < 3; i++) {
      await password.verify(i == 1 ? secret : 'nope-$i');
    }
    final hash = secrets.values[passwordHashName]!;
    for (final table in [
      ...rowColumns.keys,
      'sync_cursor',
      'outbox',
      'setting',
    ]) {
      for (final r in await db.customSelect('SELECT * FROM $table').get()) {
        final text = r.data.values.join('|');
        expect(text.contains(secret), isFalse, reason: table);
        expect(text.contains(hash), isFalse, reason: table);
      }
    }
    expect(printed, isEmpty);
  });

  test('non-ASCII passwords work', () async {
    await password.set('pässwörd-ñ-密码');
    expect(await password.verify('pässwörd-ñ-密码'), isTrue);
    expect(await password.verify('passwörd-ñ-密码'), isFalse);
  });
}
