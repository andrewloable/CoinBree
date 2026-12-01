import 'package:coinbree/security/migrating_secret_store.dart';
import 'package:coinbree/security/secret_store.dart';
import 'package:coinbree/security/secure_secret_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late SecureSecretStore store;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    store = SecureSecretStore();
  });

  test('write then read', () async {
    await store.write('a', '1');
    expect(await store.read('a'), '1');
  });

  test('read of a missing key is null', () async {
    expect(await store.read('nope'), isNull);
  });

  test('delete removes one key', () async {
    await store.write('a', '1');
    await store.write('b', '2');
    await store.delete('a');
    expect(await store.read('a'), isNull);
    expect(await store.read('b'), '2');
  });

  test('deleteAll removes everything', () async {
    await store.write('a', '1');
    await store.write('b', '2');
    await store.deleteAll();
    expect(await store.read('a'), isNull);
    expect(await store.read('b'), isNull);
  });

  test('the legacy store reads and writes', () async {
    final legacy = SecureSecretStore.legacy();
    await legacy.write('a', '1');
    expect(await legacy.read('a'), '1');
  });

  test("the app's store takes over CoinBree's keys", () async {
    expect(appSecretStore(), isA<MigratingSecretStore>());
    await appSecretStore().write(dbKeyName, 'k');
    expect(await appSecretStore().read(dbKeyName), 'k');
  });
}
