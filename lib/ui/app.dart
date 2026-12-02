import 'package:material_ui/material_ui.dart';

import '../data/account_repository.dart';
import '../data/settings_store.dart';
import '../startup.dart';
import 'app_scope.dart';
import 'desktop/home_base.dart';
import 'first_run/first_run_screen.dart';
import 'lock/lock_gate.dart';
import 'lock/privacy_cover.dart';
import 'shell/app_shell.dart';

/// Primary brand colour. branding/README.md lists the full palette.
const brandTeal = Color(0xFF0E9C9A);

/// Money coming in: green, dark enough on the light surface and light enough
/// on the dark one for 4.5:1 contrast. Spending stays the text colour: red
/// means an error in this app.
Color incomeColour(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFF8BD6A0)
    : const Color(0xFF1B6E3A);

final lightTheme = ThemeData(colorSchemeSeed: brandTeal);
final darkTheme = ThemeData(
  colorSchemeSeed: brandTeal,
  brightness: Brightness.dark,
);

class CoinBreeApp extends StatelessWidget {
  const CoinBreeApp({super.key, required this.services, this.firstRun});

  final AppServices services;

  /// The first-run screen; tests pass one with a stand-in scanner or file
  /// chooser.
  final FirstRunScreen? firstRun;

  @override
  Widget build(BuildContext context) => StreamBuilder<AppTheme>(
    stream: services.settings.watchTheme(),
    builder: (context, snap) => AppScope(
      services: services,
      child: MaterialApp(
        title: 'CoinBree',
        // Demo builds make the store screenshots: no debug banner on them.
        debugShowCheckedModeBanner: !const bool.fromEnvironment(
          'COINBREE_DEMO',
        ),
        theme: lightTheme,
        darkTheme: darkTheme,
        themeMode: switch (snap.data) {
          AppTheme.light => ThemeMode.light,
          AppTheme.dark => ThemeMode.dark,
          _ => ThemeMode.system,
        },
        // Under the gate: dialogs and sheets are hidden by a lock as well.
        builder: (context, child) => PrivacyCover(
          lock: services.lock,
          child: LockGate(lock: services.lock, child: child!),
        ),
        home: HomeBase(
          child: _Start(firstRun: firstRun ?? const FirstRunScreen()),
        ),
      ),
    ),
  );
}

/// First run while there is no account, the shell as soon as one exists.
/// The stream is made once: a rebuild (a theme change) must not start a new
/// query.
class _Start extends StatefulWidget {
  const _Start({required this.firstRun});
  final FirstRunScreen firstRun;

  @override
  State<_Start> createState() => _StartState();
}

class _StartState extends State<_Start> {
  Stream<List<AccountView>>? _accounts;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _accounts ??= AppScope.of(context).accounts.watchAll();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: _accounts,
    builder: (context, snap) => switch (snap.data) {
      null => const Scaffold(),
      [] => widget.firstRun,
      _ => const AppShell(),
    },
  );
}
