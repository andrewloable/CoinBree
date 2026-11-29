import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sodium/sodium_sumo.dart';
import 'package:sqlite3/sqlite3.dart';

import 'spike_options.dart';

/// Answered by ios/Runner/AppDelegate.swift. Kept after the spike.
const storageChannel = MethodChannel('coinbree/storage');

String _hex(Uint8List b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

/// Replaces the home folder by ~ so no user name reaches a log line.
String _tilde(String path) {
  final home = Platform.environment['HOME'];
  if (home != null && home.isNotEmpty && path.startsWith(home)) {
    return '~${path.substring(home.length)}';
  }
  // A simulator's HOME is its container, not the Mac's home folder.
  return path.replaceFirst(RegExp(r'^/(Users|home)/[^/]+'), '~');
}

/// One button per native piece; every result goes to [log].
class PlatformChecksPage extends StatelessWidget {
  const PlatformChecksPage({super.key, required this.log});
  final void Function(String) log;

  Future<void> _run(String name, Future<void> Function() check) async {
    log('--- $name');
    try {
      await check();
    } catch (e) {
      log('$name failed: ${e.runtimeType}: $e');
    }
  }

  Future<void> encryptedDatabase() async {
    final dir = await getApplicationSupportDirectory();
    final path = '${dir.path}/coinbree-spike/probe.db';
    File(path).parent.createSync(recursive: true);
    final file = File(path);
    if (file.existsSync()) file.deleteSync();
    final rnd = Random.secure();
    final r = Uint8List.fromList(List.generate(32, (_) => rnd.nextInt(256)));
    void keyed(Database db, Uint8List k) {
      db.execute("PRAGMA cipher = 'sqlcipher'");
      db.execute('PRAGMA legacy = 4');
      db.execute("PRAGMA key = \"x'${_hex(k)}'\"");
    }

    var db = sqlite3.open(path);
    final cipher = db.select('PRAGMA cipher');
    log(
      cipher.isEmpty
          ? 'NOT ENCRYPTED BUILD'
          : 'PRAGMA cipher returns ${cipher.first.values.first}',
    );
    keyed(db, r);
    db.execute('CREATE TABLE probe (t TEXT)');
    db.execute("INSERT INTO probe VALUES ('coinbree probe')");
    db.close();

    db = sqlite3.open(path);
    keyed(db, r);
    log('read back: ${db.select('SELECT t FROM probe').first['t']}');
    db.close();

    db = sqlite3.open(path);
    final wrong = Uint8List.fromList(r.map((b) => b ^ 0xff).toList());
    keyed(db, wrong);
    try {
      db.select('SELECT count(*) FROM sqlite_master');
      log('WRONG KEY WAS ACCEPTED');
    } on SqliteException catch (e) {
      log('wrong key fails: ${e.message}');
    }
    db.close();

    final head = file.openSync()..setPositionSync(0);
    final first = head.readSync(16);
    head.closeSync();
    final plain = Uint8List.fromList([...'SQLite format 3'.codeUnits, 0]);
    final same =
        first.length == 16 &&
        List.generate(16, (i) => first[i] == plain[i]).every((x) => x);
    log(
      same ? 'FILE STARTS WITH THE SQLITE HEADER' : 'file header is not plain',
    );
    file.deleteSync();
  }

  Future<void> libsodium() async {
    final w = Stopwatch()..start();
    final sodium = await SodiumSumoInit.init();
    log('init ${w.elapsedMilliseconds} ms, libsodium ${sodium.version}');
    final aead = sodium.crypto.aeadXChaCha20Poly1305IETF;
    final key = aead.keygen();
    final nonce = sodium.randombytes.buf(aead.nonceBytes);
    final message = sodium.randombytes.buf(1000);
    w.reset();
    final ct = aead.encrypt(message: message, nonce: nonce, key: key);
    final pt = aead.decrypt(cipherText: ct, nonce: nonce, key: key);
    final ok =
        pt.length == 1000 &&
        List.generate(1000, (i) => pt[i] == message[i]).every((x) => x);
    log('round trip ${ok ? 'ok' : 'WRONG'} in ${w.elapsedMilliseconds} ms');
    final tampered = Uint8List.fromList(ct)..[10] ^= 1;
    try {
      aead.decrypt(cipherText: tampered, nonce: nonce, key: key);
      log('TAMPERED CIPHERTEXT WAS ACCEPTED');
    } on SodiumException {
      log('tampered ciphertext rejected');
    }
    key.dispose();
    final pwhash = sodium.crypto.pwhash;
    w.reset();
    final hash = pwhash.str(
      password: 'correct horse',
      opsLimit: pwhash.opsLimitInteractive,
      memLimit: pwhash.memLimitInteractive,
    );
    log('Argon2id hash in ${w.elapsedMilliseconds} ms');
    w.reset();
    final verified = pwhash.strVerify(
      passwordHash: hash,
      password: 'correct horse',
    );
    log(
      'password ${verified ? 'verified' : 'NOT VERIFIED'} '
      'in ${w.elapsedMilliseconds} ms',
    );
  }

  Future<void> deviceUnlock() async {
    final auth = LocalAuthentication();
    Future<void> step(String name, Future<Object?> Function() f) async {
      try {
        log('$name: ${await f()}');
      } on LocalAuthException catch (e) {
        log('$name: LocalAuthException ${e.code.name}');
      } on PlatformException catch (e) {
        log('$name: PlatformException ${e.code}');
      }
    }

    await step('isDeviceSupported', auth.isDeviceSupported);
    await step('canCheckBiometrics', () => auth.canCheckBiometrics);
    await step('getAvailableBiometrics', auth.getAvailableBiometrics);
    await step(
      'authenticate',
      () => auth.authenticate(
        localizedReason: 'Unlock the CoinBree spike',
        biometricOnly: false,
      ),
    );
  }

  Future<void> secureStorage() async {
    const apple = IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
      synchronizable: false,
    );
    const storage = FlutterSecureStorage();
    const k = 'coinbree_spike_probe';
    Future<void> probe(String label, MacOsOptions mac) async {
      try {
        await storage.write(
          key: k,
          value: 'probe',
          iOptions: apple,
          mOptions: mac,
        );
        final got = await storage.read(key: k, iOptions: apple, mOptions: mac);
        await storage.delete(key: k, iOptions: apple, mOptions: mac);
        final gone = await storage.read(key: k, iOptions: apple, mOptions: mac);
        log('$label: read $got, after delete $gone');
      } on PlatformException catch (e) {
        log('$label: PlatformException ${e.code}: ${e.message}');
      }
    }

    await probe(
      'secure storage',
      const MacOsOptions(
        accessibility: KeychainAccessibility.first_unlock_this_device,
        synchronizable: false,
      ),
    );
    // The data protection keychain needs a keychain-access-groups
    // entitlement, which needs a signing team. Try the login keychain too.
    if (Platform.isMacOS) {
      await probe(
        'secure storage, login keychain',
        const MacOsOptions(
          accessibility: KeychainAccessibility.first_unlock_this_device,
          synchronizable: false,
          usesDataProtectionKeychain: false,
        ),
      );
    }
  }

  Future<void> storageFolders() async {
    final dir = await getApplicationSupportDirectory();
    final pear = '${dir.path}/flutter_pear';
    log('application support: ${_tilde(dir.path)}');
    log(
      'flutter_pear/pear-corestore exists: '
      '${Directory('$pear/pear-corestore').existsSync()}',
    );
    if (Platform.isIOS) {
      for (final p in [pear, dir.path]) {
        try {
          final v = await storageChannel.invokeMethod<bool>(
            'isExcludedFromBackup',
            p,
          );
          log('${_tilde(p)} excluded from backup: $v');
        } on PlatformException catch (e) {
          log('${_tilde(p)}: ${e.code}');
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Platform checks')),
    body: ListView(
      padding: const EdgeInsets.all(12),
      children: [
        for (final (name, f) in [
          ('Encrypted database', encryptedDatabase),
          ('libsodium', libsodium),
          ('Device unlock', deviceUnlock),
          ('Secure storage', secureStorage),
          ('Storage folders', storageFolders),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FilledButton(
              onPressed: () => _run(name, f),
              child: Text(name),
            ),
          ),
      ],
    ),
  );

  /// Runs every check in order, for a self-test run.
  Future<void> runAll() async {
    await _run('Encrypted database', encryptedDatabase);
    await _run('libsodium', libsodium);
    // SPIKE_SKIP_UNLOCK leaves out the system prompt on a repeat run.
    if (!spikeFlag('SPIKE_SKIP_UNLOCK')) {
      await _run('Device unlock', deviceUnlock);
    }
    await _run('Secure storage', secureStorage);
    await _run('Storage folders', storageFolders);
  }
}
