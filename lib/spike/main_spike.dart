// Phase 0 spike: flutter run -t lib/spike/main_spike.dart -d <device>
// Throwaway. Nothing outside lib/spike/ may import from here.
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../sync/instance_activation.dart';
import '../sync/single_instance.dart';
import 'spike_app.dart';
import 'spike_options.dart';

// Held for the life of the process; the OS frees the lock when it ends.
RandomAccessFile? _instanceLock;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  loadSpikeSettings((await getApplicationSupportDirectory()).path);
  if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
    final dir = await getApplicationSupportDirectory();
    _instanceLock = await claimSingleInstance(
      '${dir.path}/coinbree-spike/instance.lock',
    );
    if (_instanceLock == null) {
      await activateRunningInstance();
      exit(0);
    }
  }
  runApp(const SpikeApp());
}
