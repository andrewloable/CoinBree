import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'data/demo_data.dart';
import 'security/device_auth.dart';
import 'startup.dart';
import 'sync/instance_activation.dart';
import 'ui/start_gate.dart';

// Held for the life of the process; the OS frees the lock when it ends.
// Never read: keeping it referenced is the point.
// ignore: unused_element
InstanceClaim? _instance;

const _demo = bool.fromEnvironment('COINBREE_DEMO');

String _today() => DateTime.now().toIso8601String().substring(0, 10);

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
  final folder = '${support.path}/coinbree';
  final secrets = await chooseAppSecretStore(folder);
  runApp(
    StartGate(
      start:
          startApp(
            secrets: secrets.store,
            folder: folder,
            auth: auth,
            secretsInFile: secrets.inFile,
          ).then((s) async {
            // Invented data for store screenshots: debug builds only.
            if (_demo && !kReleaseMode) {
              await seedDemoData(s, today: _today());
            }
            return s;
          }),
    ),
  );
}
