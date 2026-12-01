import 'dart:math';

import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/settings_store.dart';
import 'package:coinbree/security/attempt_limiter.dart';
import 'package:coinbree/security/local_password.dart';
import 'package:coinbree/security/lock_controller.dart';
import 'package:coinbree/security/secret_store.dart';
import 'package:coinbree/security/sodium_loader.dart';
import 'package:coinbree/sync/sync_key.dart';
import 'package:drift/native.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_device_auth.dart';
import '../support/memory_secret_store.dart';
import '../support/test_node.dart';

void main() {
  late AppDatabase db;
  late SettingsStore settings;
  late MemorySecretStore secrets;
  late FakeDeviceAuth auth;
  late LocalPassword password;
  var now = 0;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    settings = SettingsStore(db);
    secrets = MemorySecretStore();
    auth = FakeDeviceAuth();
    password = LocalPassword(secrets, await loadSodium());
    now = 1000000;
  });
  tearDown(() => db.close());

  Future<LockController> controller() async {
    final c = LockController(
      settings: settings,
      auth: auth,
      password: password,
      limiter: AttemptLimiter(settings, nowMs: () => now),
      nowMs: () => now,
    );
    await c.init();
    return c;
  }

  Future<LockController> unlockedByDevice() async {
    final c = await controller();
    await c.unlockWithDevice();
    expect(c.locked, isFalse);
    return c;
  }

  test('a device that can authenticate is locked by the device', () async {
    final c = await controller();
    expect((c.mode, c.locked), (LockMode.device, true));
  });

  test('a device that cannot, with no password, needs setup', () async {
    auth.isAvailable = false;
    final c = await controller();
    expect((c.mode, c.locked), (LockMode.setupNeeded, true));
  });

  test('a device that cannot, with a password, is locked by it', () async {
    auth.isAvailable = false;
    await password.set('secret-pass');
    final c = await controller();
    expect((c.mode, c.locked), (LockMode.password, true));
  });

  test('the lock turned off', () async {
    await settings.set('lock_enabled', 'false');
    final c = await controller();
    expect((c.mode, c.locked), (LockMode.off, false));
  });

  test('device unlock', () async {
    final c = await controller();
    auth.nextResult = false;
    expect(await c.unlockWithDevice(), isFalse);
    expect(c.locked, isTrue);
    auth.nextResult = true;
    expect(await c.unlockWithDevice(), isTrue);
    expect(c.locked, isFalse);
    expect(auth.reasons.last, 'Unlock CoinBree');
  });

  group('with a password', () {
    late LockController c;
    setUp(() async {
      auth.isAvailable = false;
      await password.set('secret-pass');
      c = await controller();
    });

    test('password unlock', () async {
      expect(await c.unlockWithPassword('wrong-pass'), PasswordResult.wrong);
      expect(c.locked, isTrue);
      expect(await c.unlockWithPassword('secret-pass'), PasswordResult.ok);
      expect(c.locked, isFalse);
    });

    test('the third wrong password makes the next attempt wait', () async {
      for (var i = 0; i < 3; i++) {
        expect(await c.unlockWithPassword('wrong-$i'), PasswordResult.wrong);
      }
      expect(await c.unlockWithPassword('secret-pass'), PasswordResult.wait);
      expect(await settings.get('lock_failures'), '3');
      expect(await c.waitRemaining(), const Duration(seconds: 5));
      now += 5000;
      expect(await c.unlockWithPassword('secret-pass'), PasswordResult.ok);
      expect(c.locked, isFalse);
    });

    test('confirm with only a local password asks for it', () async {
      await c.unlockWithPassword('secret-pass');
      expect(await c.confirm('Show the sync key'), isFalse);
      expect(c.confirmNeedsPassword, isTrue);
      expect(await c.confirmWithPassword('secret-pass'), PasswordResult.ok);
      expect(c.locked, isFalse);
      c.lockNow();
      expect(await c.confirmWithPassword('secret-pass'), PasswordResult.ok);
      expect(c.locked, isTrue, reason: 'confirming does not unlock');
    });
  });

  test('finishing setup stores the password and unlocks', () async {
    auth.isAvailable = false;
    final c = await controller();
    await c.finishSetup('new-password');
    expect((c.mode, c.locked), (LockMode.password, false));
    expect(await password.verify('new-password'), isTrue);
  });

  test('setup rejects a short password', () async {
    auth.isAvailable = false;
    final c = await controller();
    await expectLater(c.finishSetup('short'), throwsArgumentError);
    expect(c.mode, LockMode.setupNeeded);
  });

  test('the app locks after the timeout in the background', () async {
    final c = await unlockedByDevice();
    c.onBackground();
    now += 61000;
    await c.onForeground();
    expect(c.locked, isTrue);
  });

  test('a short trip to the background does not lock', () async {
    final c = await unlockedByDevice();
    c.onBackground();
    now += 30000;
    await c.onForeground();
    expect(c.locked, isFalse);
  });

  test('exactly the timeout locks', () async {
    final c = await unlockedByDevice();
    c.onBackground();
    now += 60000;
    await c.onForeground();
    expect(c.locked, isTrue);
  });

  test('a timeout of zero locks on every return', () async {
    final c = await unlockedByDevice();
    await c.setTimeout(0);
    c.onBackground();
    await c.onForeground();
    expect(c.locked, isTrue);
  });

  test('two background events without a return keep the first time', () async {
    final c = await unlockedByDevice();
    c.onBackground();
    now += 50000;
    c.onBackground();
    now += 20000;
    await c.onForeground();
    expect(c.locked, isTrue);
  });

  test('the device prompt itself does not count as leaving', () async {
    // The system prompt makes the app inactive, then resumed: with a timeout
    // of zero that would lock again right after every unlock or confirm.
    final c = await controller();
    await c.setTimeout(0);
    auth.onAuthenticate = () {
      c.onBackground();
      now += 5000;
    };
    expect(await c.unlockWithDevice(), isTrue);
    await c.onForeground();
    expect(c.locked, isFalse);
    expect(await c.confirm('Show the sync key'), isTrue);
    await c.onForeground();
    expect(c.locked, isFalse);
    auth.onAuthenticate = null;
    c.onBackground();
    await c.onForeground();
    expect(c.locked, isTrue, reason: 'a real trip still counts');
  });

  test('leaving for long during a prompt still locks', () async {
    final c = await unlockedByDevice();
    await c.setTimeout(0);
    auth.onAuthenticate = () {
      c.onBackground();
      now += promptGrace.inMilliseconds;
    };
    auth.nextResult = false;
    expect(await c.confirm('Show the sync key'), isFalse);
    await c.onForeground();
    expect(c.locked, isTrue);
  });

  test('nothing locks when the lock is off', () async {
    await settings.set('lock_enabled', 'false');
    final c = await controller();
    c.onBackground();
    now += 3600000;
    await c.onForeground();
    expect(c.locked, isFalse);
    c.lockNow();
    expect(c.locked, isFalse);
  });

  test('lockNow locks', () async {
    final c = await unlockedByDevice();
    c.lockNow();
    expect(c.locked, isTrue);
  });

  test('confirm asks the device even when unlocked', () async {
    final c = await unlockedByDevice();
    final before = auth.calls;
    expect(await c.confirm('Show the sync key'), isTrue);
    expect(auth.calls, before + 1);
    expect(auth.reasons.last, 'Show the sync key');
    expect(c.confirmNeedsPassword, isFalse);
  });

  test('confirm with nothing to ask is allowed', () async {
    auth.isAvailable = false;
    await settings.set('lock_enabled', 'false');
    final c = await controller();
    expect(await c.confirm('Show the sync key'), isTrue);
  });

  test('confirm still asks when the lock is off but the device can', () async {
    await settings.set('lock_enabled', 'false');
    final c = await controller();
    auth.nextResult = false;
    expect(await c.confirm('Show the sync key'), isFalse);
    expect(auth.calls, 1);
  });

  test('the timeout round trips and an unknown value reads as 60', () async {
    final c = await controller();
    expect(c.timeoutSeconds, 60);
    await c.setTimeout(300);
    expect((await controller()).timeoutSeconds, 300);
    await settings.set('lock_timeout', '42');
    expect((await controller()).timeoutSeconds, 60);
    expect(() => c.setTimeout(42), throwsArgumentError);
  });

  test(
    'turning the lock on where nothing can authenticate asks for setup',
    () async {
      auth.isAvailable = false;
      await settings.set('lock_enabled', 'false');
      final c = await controller();
      expect(c.mode, LockMode.off);
      await c.setEnabled(true);
      expect((c.mode, c.locked), (LockMode.setupNeeded, true));
    },
  );

  test('listeners are told of every change', () async {
    final c = await controller();
    var heard = 0;
    c.addListener(() => heard++);
    await c.unlockWithDevice();
    c.lockNow();
    await c.setTimeout(300);
    await c.setEnabled(false);
    expect(heard, 4);
  });

  test(
    'turning the lock on needs a password only where nothing unlocks',
    () async {
      await settings.set('lock_enabled', 'false');
      auth.isAvailable = false;
      final c = await controller();
      expect(c.needsPasswordToTurnOn, isTrue);
      await c.setEnabled(true);
      await c.finishSetup('first-pass');
      expect(c.needsPasswordToTurnOn, isFalse);
      auth.isAvailable = true;
      await password.clear();
      await c.init();
      expect(c.needsPasswordToTurnOn, isFalse);
    },
  );

  test('changePassword stores the new one', () async {
    auth.isAvailable = false;
    await password.set('first-pass');
    final c = await controller();
    await c.changePassword('second-pass');
    expect(await password.verify('second-pass'), isTrue);
  });

  test('the lock settings stay on the device', () async {
    final hub = FakeSwarmHub();
    final a = TestNode(hub, name: 'A'), b = TestNode(hub, name: 'B');
    addTearDown(() async {
      for (final n in [a, b]) {
        await n.engine.stop();
        await n.port.dispose();
        await n.db.close();
      }
    });
    final key = SyncKey.generate(Random(1));
    await a.engine.link(key);
    await b.engine.link(key);
    await settle([a, b]);
    final sodium = await loadSodium();
    LockController on(TestNode n) => LockController(
      settings: SettingsStore(n.db),
      auth: auth,
      password: LocalPassword(n.secrets, sodium),
      limiter: AttemptLimiter(SettingsStore(n.db), nowMs: () => now),
      nowMs: () => now,
    );
    final ca = on(a)..addListener(() {});
    await ca.init();
    await ca.setEnabled(false);
    await ca.setTimeout(300);
    await ca.changePassword('secret-pass');
    await a.addTxn('after');
    await settle([a, b]);
    final keys = [
      for (final r in await b.db.select(b.db.settings).get()) r.key,
    ];
    expect(keys.where((k) => k.startsWith('lock_')), isEmpty);
    expect(b.secrets.values.containsKey(passwordHashName), isFalse);
    final cb = on(b);
    await cb.init();
    expect((cb.mode, cb.timeoutSeconds), (LockMode.device, 60));
  });
}
