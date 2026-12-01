import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/security/erase.dart';
import 'package:coinbree/security/secret_store.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/sync/p2p_port.dart';
import 'package:coinbree/sync/sync_key.dart';
import 'package:coinbree/sync/sync_status.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_secret_store.dart';
import '../support/rpc_p2p_port.dart';

void main() {
  late FakeSwarmHub hub;
  late List<Directory> dirs;
  var factoryCalls = 0;

  setUp(() {
    hub = FakeSwarmHub();
    dirs = [];
    factoryCalls = 0;
  });
  tearDown(() {
    for (final d in dirs) {
      if (d.existsSync()) d.deleteSync(recursive: true);
    }
  });

  Future<P2pPort> port() async {
    factoryCalls++;
    return RpcP2pPort(FakeBareWorklet(hub: hub));
  }

  Future<AppServices> start({MemorySecretStore? secrets, String? folder}) {
    final String dir;
    if (folder != null) {
      dir = folder;
    } else {
      final d = Directory.systemTemp.createTempSync('erase-');
      dirs.add(d);
      dir = d.path;
    }
    return startApp(
      secrets: secrets ?? MemorySecretStore(),
      folder: dir,
      portFactory: port,
    );
  }

  Future<void> until(FutureOr<bool> Function() ok) async {
    final w = Stopwatch()..start();
    while (!await ok()) {
      if (w.elapsed > const Duration(seconds: 5)) {
        throw TimeoutException('condition not met');
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  MemorySecretStore secretsOf(AppServices s) => s.secrets as MemorySecretStore;

  test('erase removes the database file and its journal files', () async {
    final s = await start();
    final wal = File('${s.folder}/coinbree.db-wal')..writeAsStringSync('x');
    expect(File('${s.folder}/coinbree.db').existsSync(), isTrue);
    await eraseThisDevice(s);
    expect(File('${s.folder}/coinbree.db').existsSync(), isFalse);
    expect(wal.existsSync(), isFalse);
  });

  test('erase removes every stored secret', () async {
    final s = await start();
    final secrets = secretsOf(s);
    await secrets.write(syncKeyName, SyncKey.generate().compact);
    await secrets.write(passwordHashName, r'$argon2id$x');
    expect(secrets.values.containsKey(dbKeyName), isTrue);
    await eraseThisDevice(s);
    expect(secrets.values, isEmpty);
  });

  test('erase leaves the folder, the lock file and unrelated files', () async {
    final s = await start();
    final notes = File('${s.folder}/notes.txt')..writeAsStringSync('mine');
    final lock = File('${s.folder}/instance.lock')..writeAsStringSync('');
    File('${s.folder}/import.tmp').writeAsStringSync('copy');
    await eraseThisDevice(s);
    expect(Directory(s.folder).existsSync(), isTrue);
    expect(notes.existsSync(), isTrue);
    expect(lock.existsSync(), isTrue);
    expect(File('${s.folder}/import.tmp').existsSync(), isFalse);
  });

  test('a start after erase is a first run', () async {
    final s = await start();
    final secrets = secretsOf(s);
    final oldKey = secrets.values[dbKeyName];
    await s.accounts.create(
      name: 'Cash',
      type: AccountType.cash,
      currency: 'PHP',
    );
    await eraseThisDevice(s);
    final again = await start(secrets: secrets, folder: s.folder);
    addTearDown(again.dispose);
    expect(secrets.values[dbKeyName], isNot(oldKey));
    expect(await again.accounts.watchAll().first, isEmpty);
    expect(again.engine.status.value.state, SyncState.notLinked);
  });

  test('erase stops the engine first', () async {
    final s = await start();
    await s.engine.link(SyncKey.generate(Random(1)));
    expect(factoryCalls, 1);
    var updates = 0;
    await eraseThisDevice(s);
    s.engine.status.addListener(() => updates++);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(updates, 0);
    expect(factoryCalls, 1);
    expect(s.engine.deviceId, isNull);
  });

  test('erase continues when one step fails', () async {
    final s = await start();
    final secrets = secretsOf(s);
    await expectLater(
      eraseThisDevice(
        s,
        deleteFile: (f) async => throw FileSystemException('busy', f.path),
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(secrets.values, isEmpty);
  });

  test('data comes back after linking again', () async {
    final key = SyncKey.generate(Random(2));
    final a = await start();
    addTearDown(a.dispose);
    final acc = await a.accounts.create(
      name: 'Cash',
      type: AccountType.cash,
      currency: 'PHP',
    );
    await a.txns.addEntry(
      kind: TxnKind.expense,
      amountMinor: 100,
      accountId: acc,
      date: '2026-11-28',
    );
    await a.engine.link(key);
    final b = await start();
    await b.engine.link(key);
    await until(() async => (await b.accounts.watchAll().first).isNotEmpty);
    final secrets = secretsOf(b);
    await eraseThisDevice(b);
    final again = await start(secrets: secrets, folder: b.folder);
    addTearDown(again.dispose);
    expect(await again.accounts.watchAll().first, isEmpty);
    await again.engine.link(key);
    await until(() async => (await again.accounts.watchAll().first).isNotEmpty);
  });
}
