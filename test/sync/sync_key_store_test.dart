import 'dart:math';

import 'package:coinbree/security/secret_store.dart';
import 'package:coinbree/sync/sync_key.dart';
import 'package:coinbree/sync/sync_key_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_secret_store.dart';

void main() {
  late MemorySecretStore secrets;
  late SyncKeyStore store;

  setUp(() {
    secrets = MemorySecretStore()..values[dbKeyName] = 'database key';
    store = SyncKeyStore(secrets);
  });

  test('read is null on a fresh store', () async {
    expect(await store.read(), isNull);
  });

  test('create stores a key and returns it', () async {
    final k = await store.create();
    expect(await store.read(), k);
    final stored = secrets.values[syncKeyName]!;
    expect(stored.length, 28);
    expect(stored.contains('-'), isFalse);
  });

  test('create refuses when a key exists', () async {
    final k = await store.create();
    await expectLater(store.create(), throwsStateError);
    expect(await store.read(), k);
  });

  test('replace overwrites', () async {
    await store.create();
    final k2 = SyncKey.generate(Random(9));
    await store.replace(k2);
    expect(await store.read(), k2);
  });

  test('clear removes the key', () async {
    await store.create();
    await store.clear();
    expect(await store.read(), isNull);
    expect(secrets.values.containsKey(syncKeyName), isFalse);
  });

  test('a damaged stored value reads as null', () async {
    secrets.values[syncKeyName] = 'garbage';
    expect(await store.read(), isNull);
  });

  test('create uses the given random', () async {
    final a = await SyncKeyStore(
      MemorySecretStore(),
      random: Random(3),
    ).create();
    final b = await SyncKeyStore(
      MemorySecretStore(),
      random: Random(3),
    ).create();
    expect(a, b);
  });

  test('only the sync_key entry is touched', () async {
    await store.read();
    await store.create();
    await store.replace(SyncKey.generate(Random(1)));
    await store.clear();
    expect(secrets.values, {dbKeyName: 'database key'});
  });
}
