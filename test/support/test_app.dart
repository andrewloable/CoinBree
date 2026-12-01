import 'dart:io';

import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/security/device_auth.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/sync/p2p_port.dart';
import 'package:coinbree/ui/app.dart';
import 'package:coinbree/ui/first_run/first_run_screen.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_device_auth.dart';
import 'memory_secret_store.dart';
import 'rpc_p2p_port.dart';

/// A fresh, real set of services in a temporary folder: a device already
/// set up, with a Cash account in PHP and the starter categories, or with
/// [firstRun] an empty one. Call it inside tester.runAsync in a widget test,
/// because it does real file work.
///
/// [portFactory] defaults to a fake network, so no widget test can ever
/// start the real P2P runtime.
///
/// [auth] defaults to a device that cannot authenticate, and the app lock is
/// turned off unless [lock] is set, so a test sees the app at once. [nowMs]
/// defaults to a fixed time.
Future<AppServices> testServices({
  bool firstRun = false,
  Future<P2pPort> Function()? portFactory,
  DeviceAuth? auth,
  bool lock = false,
  int Function()? nowMs,
  bool secretsInFile = false,
}) async {
  final tmp = Directory.systemTemp.createTempSync('coinbree-ui-');
  final s = await startApp(
    secrets: MemorySecretStore(),
    folder: tmp.path,
    nowMs: nowMs ?? () => DateTime.utc(2026, 11, 28, 12).millisecondsSinceEpoch,
    portFactory:
        portFactory ??
        () async => RpcP2pPort(FakeBareWorklet(hub: FakeSwarmHub())),
    auth: auth ?? (FakeDeviceAuth()..isAvailable = false),
    secretsInFile: secretsInFile,
  );
  if (!lock) await s.lock.setEnabled(false);
  if (!firstRun) {
    await s.accounts.create(
      name: 'Cash',
      type: AccountType.cash,
      currency: 'PHP',
    );
    await s.categories.seedStarter();
  }
  return s;
}

/// The real app over [services].
Widget testApp(AppServices services, {FirstRunScreen? firstRun}) =>
    CoinBreeApp(services: services, firstRun: firstRun);

/// Closes [services] and removes its temporary folder.
Future<void> closeTestServices(AppServices services) async {
  await services.dispose();
  Directory(services.folder).deleteSync(recursive: true);
}

/// Ends a widget test that used [testServices]. The database is closed
/// before the widgets are removed: the other way round, drift's stream
/// clean-up waits on a timer that a widget test's fake clock never fires.
Future<void> closeApp(WidgetTester tester, AppServices services) async {
  await tester.runAsync(() => closeTestServices(services));
  await tester.pumpWidget(const SizedBox());
}

/// Lets database work started by a tap finish, then settles the frames.
/// Some of that work only moves on in real time, which a widget test's fake
/// clock does not give, so frames and short real waits alternate.
Future<void> settle(WidgetTester tester, {int rounds = 4}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  await tester.pumpAndSettle();
}
