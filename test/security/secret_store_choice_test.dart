import 'dart:io';

import 'package:coinbree/security/file_secret_store.dart';
import 'package:coinbree/security/secret_store.dart';
import 'package:coinbree/security/secret_store_choice.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// A secure store that counts calls and can fail or lie.
final class Probe implements SecretStore {
  Probe({this.fails = false, this.lies = false});
  final bool fails;
  final bool lies;
  final values = <String, String>{};
  var calls = 0;

  void _call() {
    calls++;
    if (fails) throw StateError('no secret service');
  }

  @override
  Future<String?> read(String key) async {
    _call();
    return lies ? 'something else' : values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    _call();
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _call();
    values.remove(key);
  }

  @override
  Future<void> deleteAll() async {
    _call();
    values.clear();
  }
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('choice-'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<SecretStoreChoice> choose(SecretStore secure, TargetPlatform p) =>
      chooseSecretStore(folder: dir.path, secure: secure, platform: p);

  test('other platforms use the secure store and never probe it', () async {
    for (final p in [
      TargetPlatform.macOS,
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.windows,
    ]) {
      final secure = Probe(fails: true);
      final c = await choose(secure, p);
      expect((c.store, c.inFile, secure.calls), (secure, false, 0));
    }
  });

  test('on Linux a working secure store is used', () async {
    final secure = Probe();
    final c = await choose(secure, TargetPlatform.linux);
    expect((c.store, c.inFile), (secure, false));
    expect(secure.values, isEmpty, reason: 'the probe key is gone');
    expect(File('${dir.path}/keys.json').existsSync(), isFalse);
  });

  test('on Linux a secure store that throws leads to the file', () async {
    final c = await choose(Probe(fails: true), TargetPlatform.linux);
    expect(c.inFile, isTrue);
    expect(c.store, isA<FileSecretStore>());
  });

  test(
    'on Linux a store that reads back something else leads to the file',
    () async {
      final c = await choose(Probe(lies: true), TargetPlatform.linux);
      expect(c.inFile, isTrue);
    },
  );

  test(
    'an existing key file is used even when the secure store works',
    () async {
      File('${dir.path}/keys.json').writeAsStringSync('{}');
      final secure = Probe();
      final c = await choose(secure, TargetPlatform.linux);
      expect(c.inFile, isTrue);
      expect(secure.calls, 0);
    },
  );

  test('the choice is the same on the next start', () async {
    final first = await choose(Probe(fails: true), TargetPlatform.linux);
    await first.store.write(dbKeyName, 'k');
    final again = await choose(Probe(), TargetPlatform.linux);
    expect(again.inFile, isTrue);
    expect(await again.store.read(dbKeyName), 'k');
  });
}
