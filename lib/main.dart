import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'data/demo_data.dart';
import 'security/demo_storage.dart';
import 'security/device_auth.dart';
import 'security/screen_capture.dart';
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
  // A demo debug build keeps its invented data apart from the real library
  // on this device: its own folder (and so its own lock) and key names.
  final demo = usesDemoStorage(demo: _demo, release: kReleaseMode);
  final folder = appFolder(support.path, demo: demo);
  final claim = _instance = await claimDesktopInstance(folder: folder);
  if (!claim.granted) {
    // A copy is already running: bring it forward and leave.
    await activateRunningInstance();
    exit(0);
  }
  final secrets = await chooseAppSecretStore(folder, demo: demo);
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
            if (demo) await seedDemoData(s, today: _today());
            await allowCaptureForDemo(demo: _demo, release: kReleaseMode);
            return s;
          }),
    ),
  );
}
