import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'security/secure_secret_store.dart';
import 'startup.dart';
import 'ui/app.dart';
import 'ui/start_failure_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final support = await getApplicationSupportDirectory();
  try {
    final services = await startApp(
      secrets: SecureSecretStore(),
      folder: '${support.path}/coinbree',
    );
    runApp(CoinBreeApp(services: services));
  } on StartFailure catch (e) {
    runApp(MaterialApp(home: StartFailureScreen(problem: e.problem)));
  }
}
