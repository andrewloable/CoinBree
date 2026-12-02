import 'package:coinbree/security/demo_storage.dart';
import 'package:coinbree/security/secret_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_secret_store.dart';

void main() {
  group('a demo run keeps its keys apart', () {
    late MemorySecretStore keychain;
    late SecretStore demo;
    setUp(() {
      keychain = MemorySecretStore()
        ..values[dbKeyName] = 'real-db-key'
        ..values[syncKeyName] = 'real-sync-key'
        ..values['other app'] = 'not ours';
      demo = demoSecretStore(keychain);
    });

    test('it never reads the real keys', () async {
      expect(await demo.read(dbKeyName), isNull);
      expect(await demo.read(syncKeyName), isNull);
    });

    test('it writes under its own names', () async {
      await demo.write(dbKeyName, 'demo-db-key');
      expect(await demo.read(dbKeyName), 'demo-db-key');
      expect(keychain.values[dbKeyName], 'real-db-key');
      expect(keychain.values['demo.$dbKeyName'], 'demo-db-key');
    });

    test('deleting one key leaves the real one', () async {
      await demo.write(dbKeyName, 'demo-db-key');
      await demo.delete(dbKeyName);
      expect(keychain.values[dbKeyName], 'real-db-key');
      expect(keychain.values.containsKey('demo.$dbKeyName'), isFalse);
    });

    test('erasing deletes only the demo keys', () async {
      for (final k in [dbKeyName, syncKeyName, passwordHashName]) {
        await demo.write(k, 'demo');
      }
      await demo.deleteAll();
      expect(keychain.values, {
        dbKeyName: 'real-db-key',
        syncKeyName: 'real-sync-key',
        'other app': 'not ours',
      });
    });
  });

  test('a demo run has its own data folder', () {
    expect(appFolder('/support', demo: false), '/support/coinbree');
    expect(appFolder('/support', demo: true), '/support/coinbree-demo');
  });

  test('only a demo build that is not for release uses demo storage', () {
    expect(usesDemoStorage(demo: true, release: false), isTrue);
    expect(usesDemoStorage(demo: true, release: true), isFalse);
    expect(usesDemoStorage(demo: false, release: false), isFalse);
  });
}
