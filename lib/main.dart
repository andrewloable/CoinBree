import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'security/device_auth.dart';
import 'security/secure_secret_store.dart';
import 'startup.dart';
import 'sync/instance_activation.dart';
import 'ui/start_gate.dart';

// Held for the life of the process; the OS frees the lock when it ends.
// Never read: keeping it referenced is the point.
// ignore: unused_element
InstanceClaim? _instance;

Future<void> main() => runCoinBree();

/// The app's start. The device tests pass a DeviceAuth that is never
/// available, because no test can answer the system's own unlock prompt;
/// main() passes none, so the real device unlock is used.
Future<void> runCoinBree({DeviceAuth? auth}) async {
  WidgetsFlutterBinding.ensureInitialized();
  final support = await getApplicationSupportDirectory();
  final claim = _instance = await claimDesktopInstance(
    folder: '${support.path}/coinbree',
  );
  if (!claim.granted) {
    // A copy is already running: bring it forward and leave.
    await activateRunningInstance();
    exit(0);
  }
  runApp(
    StartGate(
      start: startApp(
        secrets: appSecretStore(),
        folder: '${support.path}/coinbree',
        auth: auth,
      ),
    ),
  );
}
