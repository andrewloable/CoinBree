// Every screen of the app, opened on a phone-sized view with invented demo
// data, for the large-text and accessibility audits.
import 'dart:async';

import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/backup_file.dart';
import 'package:coinbree/data/demo_data.dart';
import 'package:coinbree/data/settings_store.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/ui/entry/pickers.dart';
import 'package:coinbree/ui/app_scope.dart';
import 'package:coinbree/ui/settings/restore_screen.dart';
import 'package:coinbree/ui/shell/app_shell.dart';
import 'package:coinbree/ui/transactions/transactions_screen.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_app.dart';

/// An iPhone-sized view: 390 × 844 points.
void phoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  // The status bar and the home indicator of a phone without a home button.
  tester.view.padding = const FakeViewPadding(top: 59 * 3, bottom: 34 * 3);
  tester.view.viewPadding = const FakeViewPadding(top: 59 * 3, bottom: 34 * 3);
  addTearDown(tester.view.reset);
}

/// Where a screen starts from.
/// [empty] has one account and no transactions.
enum Start { firstRun, shell, empty, locked }

typedef AuditScreen = ({
  String name,
  Start start,
  Future<void> Function(WidgetTester tester) open,
});

/// Names in the demo data. User data may be cut short with an ellipsis; a
/// control label made by the app may not.
const demoNames = [
  'Wallet', 'Everyday', 'Travel fund', 'Cash', //
];

Future<void> _tap(WidgetTester tester, Finder f) async {
  if (f.evaluate().isEmpty) {
    for (final step in [200.0, -200.0]) {
      if (f.evaluate().isNotEmpty) break;
      try {
        await tester.scrollUntilVisible(
          f,
          step,
          maxScrolls: 30,
          scrollable: find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .hitTestable()
              .last,
        );
      } on StateError {
        // Not this way.
      }
    }
  }
  await tester.ensureVisible(f.first);
  await tester.pumpAndSettle();
  await tester.tap(f.first);
  await settle(tester);
}

Future<void> _tab(WidgetTester tester, String label) => _tap(
  tester,
  find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
);

Future<void> _setting(WidgetTester tester, String title) async {
  await _tab(tester, 'Settings');
  await _tap(tester, find.text(title));
}

Future<void> _entry(WidgetTester tester, {bool transfer = false}) async {
  await _tab(tester, 'Home');
  await _tap(tester, find.byTooltip('Add'));
  if (transfer) await _tap(tester, find.text('Transfer'));
  for (final k in ['1', '2', '5', '0']) {
    await _tap(tester, find.byKey(Key('pad-$k')));
  }
}

Future<void> _shows(WidgetTester tester, Finder f) async {
  await settle(tester);
  expect(f, findsWidgets);
}

// Left out: the Import from PocketMoney preview (it needs a library file)
// and the first-run "Receiving your data" step (it needs a second device).
final List<AuditScreen> auditScreens = [
  (name: 'first run question', start: Start.firstRun, open: (t) async {}),
  (
    name: 'first run form',
    start: Start.firstRun,
    open: (t) => _tap(t, find.text('No, this is my first')),
  ),
  (name: 'home', start: Start.shell, open: (t) => _tab(t, 'Home')),
  (name: 'entry sheet', start: Start.shell, open: (t) => _entry(t)),
  (
    name: 'transfer entry',
    start: Start.shell,
    open: (t) => _entry(t, transfer: true),
  ),
  (
    name: 'transactions',
    start: Start.shell,
    open: (t) => _tab(t, 'Transactions'),
  ),
  (
    name: 'insights by category',
    start: Start.shell,
    open: (t) => _tab(t, 'Insights'),
  ),
  (
    name: 'insights by name',
    start: Start.shell,
    open: (t) async {
      await _tab(t, 'Insights');
      await _tap(t, find.text('By name'));
    },
  ),
  (
    name: 'insights income and spending',
    start: Start.shell,
    open: (t) async {
      await _tab(t, 'Insights');
      await _tap(t, find.text('Income and spending'));
    },
  ),
  (name: 'settings', start: Start.shell, open: (t) => _tab(t, 'Settings')),
  (name: 'accounts', start: Start.shell, open: (t) => _setting(t, 'Accounts')),
  (
    name: 'account form',
    start: Start.shell,
    open: (t) async {
      await _setting(t, 'Accounts');
      await _tap(t, find.text('Wallet'));
    },
  ),
  (
    name: 'categories',
    start: Start.shell,
    open: (t) => _setting(t, 'Categories'),
  ),
  (
    name: 'currencies',
    start: Start.shell,
    open: (t) => _setting(t, 'Currencies and rates'),
  ),
  (
    name: 'rate dialog',
    start: Start.shell,
    open: (t) async {
      await _setting(t, 'Currencies and rates');
      await _tap(t, find.text('EUR'));
    },
  ),
  (
    name: 'import',
    start: Start.shell,
    open: (t) => _setting(t, 'Import from PocketMoney'),
  ),
  (
    name: 'backup and export',
    start: Start.shell,
    open: (t) => _setting(t, 'Backup and export'),
  ),
  (
    name: 'restore',
    start: Start.shell,
    open: (t) async {
      await _setting(t, 'Backup and export');
      await _tap(t, find.text('Restore from a backup file'));
    },
  ),
  (name: 'sync', start: Start.shell, open: (t) => _setting(t, 'Your devices')),
  (
    name: 'link this device',
    start: Start.shell,
    open: (t) async {
      await _setting(t, 'Your devices');
      await _tap(t, find.text('Link this device to another'));
    },
  ),
  (name: 'app lock', start: Start.shell, open: (t) => _setting(t, 'App lock')),
  (
    name: 'about',
    start: Start.shell,
    open: (t) => _setting(t, 'About CoinBree'),
  ),
  (name: 'lock screen', start: Start.locked, open: (t) async {}),
  (
    name: 'edit entry',
    start: Start.shell,
    open: (t) async {
      await _tab(t, 'Transactions');
      await _tap(
        t,
        find.descendant(
          of: find.byType(ListView).last,
          matching: find.byType(ListTile),
        ),
      );
      await _shows(t, find.text('Save changes'));
    },
  ),
  (
    name: 'home empty',
    start: Start.empty,
    open: (t) async {
      await _tab(t, 'Home');
      await _shows(t, find.textContaining('No transactions yet'));
    },
  ),
  (
    name: 'transactions empty',
    start: Start.empty,
    open: (t) async {
      await _tab(t, 'Transactions');
      await _shows(t, find.textContaining('No transactions yet'));
    },
  ),
  (
    name: 'insights empty',
    start: Start.empty,
    open: (t) async {
      await _tab(t, 'Insights');
      await _shows(t, find.textContaining('No transactions yet'));
    },
  ),
  (
    name: 'transactions no match',
    start: Start.shell,
    open: (t) async {
      await _tab(t, 'Transactions');
      await t.enterText(
        find.descendant(
          of: find.byType(TransactionsScreen),
          matching: find.byType(TextField),
        ),
        'zzzz',
      );
      await t.pump(const Duration(seconds: 1));
      await _shows(t, find.text('Nothing matches'));
    },
  ),
  (
    name: 'add a device',
    start: Start.shell,
    open: (t) async {
      await _setting(t, 'Your devices');
      await _tap(t, find.text('Add a device'));
      await _shows(t, find.textContaining('Keep this code private'));
    },
  ),
  (
    name: 'qr scanner',
    start: Start.shell,
    open: (t) async {
      await _setting(t, 'Your devices');
      await _tap(t, find.text('Link this device to another'));
      // A device with no camera, like the simulator.
      const camera = MethodChannel('plugins.flutter.io/camera');
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        camera,
        (call) async => call.method == 'availableCameras' ? <Object>[] : null,
      );
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          camera,
          null,
        ),
      );
      await _tap(t, find.text('Scan a code'));
      await _shows(t, find.textContaining('cannot use the camera'));
    },
  ),
  (
    name: 'restore preview',
    start: Start.shell,
    open: (t) async {
      final services = AppScope.read(t.element(find.byType(AppShell)));
      final backup = (await t.runAsync(
        () => buildBackup(services.store, now: DateTime(2026, 11, 30)),
      ))!;
      unawaited(
        Navigator.of(t.element(find.byType(AppShell))).push(
          MaterialPageRoute<void>(
            builder: (_) => RestoreScreen(
              choose: () async =>
                  XFile.fromData(backup, name: 'coinbree-backup.json'),
            ),
          ),
        ),
      );
      await settle(t);
      await _tap(t, find.text('Choose file'));
      await _shows(t, find.textContaining('Everything in this backup'));
    },
  ),
];

/// Starts the app for [screen] on a phone-sized view, in the dark theme when
/// [dark], and opens the screen.
/// Close it with [closeApp].
Future<AppServices> openAuditScreen(
  WidgetTester tester,
  AuditScreen screen, {
  bool dark = false,
}) async {
  phoneView(tester);
  // Starting the services on iOS calls a native API that tests do not
  // have; the screens are what is checked on each platform.
  final platform = debugDefaultTargetPlatformOverride;
  debugDefaultTargetPlatformOverride = null;
  final s = (await tester.runAsync(() async {
    final s = await testServices(
      firstRun: true,
      lock: screen.start == Start.locked,
    );
    if (screen.start == Start.empty) {
      await s.accounts.create(
        name: 'Cash',
        type: AccountType.cash,
        currency: 'USD',
      );
      await s.categories.seedStarter();
    } else if (screen.start != Start.firstRun) {
      await seedDemoData(s, today: todayIso());
    }
    if (screen.start == Start.locked) {
      await s.lock.finishSetup('audit-password-1');
    }
    if (dark) await s.settings.setTheme(AppTheme.dark);
    return s;
  }))!;
  debugDefaultTargetPlatformOverride = platform;
  await tester.pumpWidget(testApp(s));
  await settle(tester);
  if (screen.start == Start.shell || screen.start == Start.empty) {
    expect(find.byType(AppShell), findsOneWidget);
  }
  if (screen.start == Start.locked) {
    s.lock.lockNow();
    await settle(tester);
  }
  await screen.open(tester);
  return s;
}
