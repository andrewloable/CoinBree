import 'package:coinbree/security/migrating_secret_store.dart';
import 'package:coinbree/security/secret_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_secret_store.dart';

void main() {
  late MemorySecretStore own, legacy;
  late MigratingSecretStore store;

  setUp(() {
    own = MemorySecretStore();
    legacy = MemorySecretStore();
    store = MigratingSecretStore(own, legacy, keys: {dbKeyName, syncKeyName});
  });

  test('reads the own store first', () async {
    own.values[dbKeyName] = 'mine';
    legacy.values[dbKeyName] = 'old';
    expect(await store.read(dbKeyName), 'mine');
    expect(legacy.values[dbKeyName], 'old');
  });

  test('a key found only in the legacy store is moved', () async {
    legacy.values[dbKeyName] = 'old';
    expect(await store.read(dbKeyName), 'old');
    expect(own.values[dbKeyName], 'old');
    expect(legacy.values.containsKey(dbKeyName), isFalse);
  });

  test('a key not in keys is never read from legacy', () async {
    legacy.values['other_app_key'] = 'theirs';
    expect(await store.read('other_app_key'), isNull);
    expect(legacy.values['other_app_key'], 'theirs');
  });

  test('write goes to the own store; delete removes from both', () async {
    await store.write(syncKeyName, 'k');
    expect(own.values[syncKeyName], 'k');
    legacy.values[syncKeyName] = 'old';
    await store.delete(syncKeyName);
    expect(own.values.containsKey(syncKeyName), isFalse);
    expect(legacy.values.containsKey(syncKeyName), isFalse);
  });

  test("deleteAll removes only CoinBree's keys from legacy", () async {
    own.values[dbKeyName] = 'mine';
    legacy.values[dbKeyName] = 'old';
    legacy.values['other_app_key'] = 'theirs';
    await store.deleteAll();
    expect(own.values, isEmpty);
    expect(legacy.values, {'other_app_key': 'theirs'});
  });
}
