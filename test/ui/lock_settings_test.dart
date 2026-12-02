import 'dart:math';

import 'package:coinbree/security/local_password.dart';
import 'package:coinbree/security/lock_controller.dart';
import 'package:coinbree/security/secret_store.dart';
import 'package:coinbree/security/sodium_loader.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/sync/p2p_port.dart';
import 'package:coinbree/sync/sync_key.dart';
import 'package:coinbree/ui/lock/lock_screen.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../support/fake_device_auth.dart';
import '../support/rpc_p2p_port.dart';
import '../support/test_app.dart';

void main() {
  late AppServices s;
  late FakeDeviceAuth auth;
  var factoryCalls = 0;

  /// The app, unlocked, on Settings. [device]: the device can authenticate
  /// (lock on); otherwise with [password] the lock is on in password mode,
  /// and without one the lock is off. [linked] links it first.
  Future<void> start(
    WidgetTester tester, {
    bool device = true,
    String? password,
    bool linked = false,
  }) async {
    tester.view.physicalSize = const Size(600, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    factoryCalls = 0;
    auth = FakeDeviceAuth()..isAvailable = device;
    final hub = FakeSwarmHub();
    Future<P2pPort> port() async {
      factoryCalls++;
      return RpcP2pPort(FakeBareWorklet(hub: hub));
    }

    s = (await tester.runAsync(() async {
      final s = await testServices(
        auth: auth,
        lock: device || password != null,
        portFactory: port,
      );
      if (password != null) {
        await LocalPassword(s.secrets, await loadSodium()).set(password);
        await s.lock.init();
        await s.lock.unlockWithPassword(password);
      }
      if (linked) await s.engine.link(SyncKey.generate(Random(1)));
      return s;
    }))!;
    await tester.pumpWidget(testApp(s));
    await settle(tester);
    expect(s.lock.locked, isFalse);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.runAsync(() => s.engine.stop());
    await settle(tester);
    await closeApp(tester, s);
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await settle(tester);
  }

  Future<String?> setting(WidgetTester tester, String key) async =>
      await tester.runAsync<String?>(() => s.settings.get(key));

  Future<void> openSync(WidgetTester tester) =>
      tap(tester, find.text('Your devices'));

  Future<void> openLockSettings(WidgetTester tester) =>
      tap(tester, find.text('App lock'));

  group('the sync key and link codes ask first', () {
    testWidgets('opening Add a device asks first', (tester) async {
      await start(tester);
      await openSync(tester);
      final before = auth.calls;
      await tap(tester, find.text('Add a device'));
      expect(auth.calls, before + 1);
      expect(auth.reasons.last, 'Show your sync key');
      await close(tester);
    });

    testWidgets('a refused confirmation shows no key and creates none', (
      tester,
    ) async {
      await start(tester);
      await openSync(tester);
      auth.nextResult = false;
      await tap(tester, find.text('Add a device'));
      expect(find.byType(QrImageView), findsNothing);
      expect(find.widgetWithText(AppBar, 'Add a device'), findsNothing);
      expect(await tester.runAsync(() => s.secrets.read(syncKeyName)), isNull);
      await close(tester);
    });

    testWidgets('Create a new sync key asks first, and a refusal changes '
        'nothing', (tester) async {
      await start(tester, linked: true);
      final key = await tester.runAsync(() => s.secrets.read(syncKeyName));
      expect(key, isNotNull);
      await openSync(tester);
      await tap(tester, find.text('Create a new sync key'));
      final before = auth.calls;
      auth.nextResult = false;
      await tap(tester, find.text('Create a new key'));
      expect(auth.calls, before + 1);
      expect(auth.reasons.last, 'Create a new sync key');
      expect(await tester.runAsync(() => s.secrets.read(syncKeyName)), key);
      expect(find.byType(QrImageView), findsNothing);
      await close(tester);
    });

    testWidgets('Show a code asks first, and a refusal starts nothing', (
      tester,
    ) async {
      await start(tester);
      await openSync(tester);
      await tap(tester, find.text('Link this device to another'));
      final before = auth.calls;
      auth.nextResult = false;
      await tap(tester, find.text('Show a code'));
      expect(auth.calls, before + 1);
      expect(auth.reasons.last, 'Link this device');
      expect(factoryCalls, 0);
      expect(find.text('Show a code'), findsOneWidget);
      await close(tester);
    });

    testWidgets('the unlock is asked even though the app is already unlocked', (
      tester,
    ) async {
      await start(tester);
      expect(s.lock.locked, isFalse);
      await openSync(tester);
      final before = auth.calls;
      await tap(tester, find.text('Add a device'));
      expect(auth.calls, before + 1);
      expect(find.widgetWithText(AppBar, 'Add a device'), findsOneWidget);
      await close(tester);
    });
  });

  group('the lock settings', () {
    Finder tileSubtitle(String text) =>
        find.descendant(of: find.byType(ListTile), matching: find.text(text));

    testWidgets('the App lock tile shows the state', (tester) async {
      await start(tester);
      expect(tileSubtitle('On'), findsOneWidget);
      // Not in runAsync: a query the screen started on the test's clock
      // would wait for frames that runAsync holds back.
      final off = s.lock.setEnabled(false);
      await settle(tester);
      await off;
      expect(tileSubtitle('Off'), findsOneWidget);
      await close(tester);
    });

    testWidgets('the tile says a password is needed where nothing unlocks', (
      tester,
    ) async {
      await start(tester, device: false);
      expect(tileSubtitle('Set a password to turn it on'), findsOneWidget);
      await close(tester);
    });

    testWidgets('turning the lock off asks first', (tester) async {
      await start(tester);
      await openLockSettings(tester);
      final toggle = find.widgetWithText(SwitchListTile, 'Lock CoinBree');
      auth.nextResult = false;
      await tap(tester, toggle);
      expect(auth.reasons.last, 'Turn off the app lock');
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      expect(s.lock.mode, LockMode.device);
      auth.nextResult = true;
      await tap(tester, toggle);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      expect(await setting(tester, 'lock_enabled'), 'false');
      await close(tester);
    });

    testWidgets('turning it on where nothing can authenticate opens password '
        'setup', (tester) async {
      await start(tester, device: false);
      await openLockSettings(tester);
      await tap(tester, find.widgetWithText(SwitchListTile, 'Lock CoinBree'));
      expect(find.byType(LockScreen), findsOneWidget);
      expect(find.textContaining('Choose a password'), findsOneWidget);
      await close(tester);
    });

    testWidgets('choosing 5 minutes stores 300', (tester) async {
      await start(tester);
      await openLockSettings(tester);
      await tap(tester, find.byType(DropdownButton<int>));
      await tap(tester, find.text('5 minutes').last);
      expect(await setting(tester, 'lock_timeout'), '300');
      expect(s.lock.timeoutSeconds, 300);
      expect(
        tester
            .widget<DropdownButton<int>>(find.byType(DropdownButton<int>))
            .value,
        300,
      );
      await close(tester);
    });

    testWidgets('change password has a key icon', (tester) async {
      await start(tester, device: false, password: 'first-pass');
      await openLockSettings(tester);
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, 'Change password'),
          matching: find.byIcon(Icons.key_outlined),
        ),
        findsOneWidget,
      );
      await close(tester);
    });

    testWidgets('lock after offers exactly the timeouts', (tester) async {
      await start(tester);
      await openLockSettings(tester);
      final menu = tester.widget<DropdownButton<int>>(
        find.byType(DropdownButton<int>),
      );
      expect([for (final i in menu.items!) i.value], lockTimeouts);
      await close(tester);
    });

    testWidgets('Change password needs the current one', (tester) async {
      await start(tester, device: false, password: 'first-pass');
      await openLockSettings(tester);
      await tap(tester, find.text('Change password'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Password'),
        'wrong-pass',
      );
      await tap(tester, find.widgetWithText(FilledButton, 'Continue'));
      expect(find.text('Wrong password.'), findsOneWidget);
      await tap(tester, find.text('Cancel'));
      expect(find.byType(AlertDialog), findsNothing);
      Future<bool> verify(String p) async => (await tester.runAsync(
        () async => LocalPassword(s.secrets, await loadSodium()).verify(p),
      ))!;
      expect(await verify('first-pass'), isTrue);

      await tap(tester, find.text('Change password'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Password'),
        'first-pass',
      );
      await tap(tester, find.widgetWithText(FilledButton, 'Continue'));
      await tester.enterText(
        find.widgetWithText(TextField, 'New password'),
        'second-pass',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'New password again'),
        'second-pass',
      );
      await tester.pump();
      await tap(tester, find.widgetWithText(FilledButton, 'Change'));
      expect(await verify('second-pass'), isTrue);
      expect(find.byType(AlertDialog), findsNothing);
      await close(tester);
    });

    testWidgets('the screen says what unlocks this device, for both modes', (
      tester,
    ) async {
      await start(tester);
      await openLockSettings(tester);
      expect(
        find.text("Unlocks with this device's biometrics or screen lock."),
        findsOneWidget,
      );
      expect(
        find.text(
          'The lock and its settings stay on this device. Your other devices '
          'have their own.',
        ),
        findsOneWidget,
      );
      expect(find.text('Change password'), findsNothing);
      await close(tester);
    });

    testWidgets('password mode says so', (tester) async {
      await start(tester, device: false, password: 'first-pass');
      await openLockSettings(tester);
      expect(
        find.text('Unlocks with a password kept only on this device.'),
        findsOneWidget,
      );
      await close(tester);
    });
  });
}
