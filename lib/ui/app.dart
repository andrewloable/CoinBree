import 'package:material_ui/material_ui.dart';

import '../data/settings_store.dart';
import '../startup.dart';
import 'app_scope.dart';
import 'first_run/first_run_screen.dart';
import 'shell/app_shell.dart';

/// Primary brand colour. branding/README.md lists the full palette.
const brandTeal = Color(0xFF0E9C9A);

final lightTheme = ThemeData(colorSchemeSeed: brandTeal);
final darkTheme = ThemeData(
  colorSchemeSeed: brandTeal,
  brightness: Brightness.dark,
);

class CoinBreeApp extends StatelessWidget {
  const CoinBreeApp({super.key, required this.services});

  final AppServices services;

  @override
  Widget build(BuildContext context) => StreamBuilder<AppTheme>(
    stream: services.settings.watchTheme(),
    builder: (context, snap) => AppScope(
      services: services,
      child: MaterialApp(
        title: 'CoinBree',
        theme: lightTheme,
        darkTheme: darkTheme,
        themeMode: switch (snap.data) {
          AppTheme.light => ThemeMode.light,
          AppTheme.dark => ThemeMode.dark,
          _ => ThemeMode.system,
        },
        home: const _Start(),
      ),
    ),
  );
}

/// First run while there is no account, the shell as soon as one exists.
class _Start extends StatelessWidget {
  const _Start();

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: AppScope.of(context).accounts.watchAll(),
    builder: (context, snap) => switch (snap.data) {
      null => const Scaffold(),
      [] => const FirstRunScreen(),
      _ => const AppShell(),
    },
  );
}
