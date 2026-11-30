import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'security/secure_secret_store.dart';
import 'startup.dart';
import 'ui/start_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final support = await getApplicationSupportDirectory();
  runApp(
    StartGate(
      start: startApp(
        secrets: SecureSecretStore(),
        folder: '${support.path}/coinbree',
      ),
    ),
  );
}
