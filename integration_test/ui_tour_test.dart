// A tour of every screen, for UI reviews and store screenshots. Run on a
// simulator with no CoinBree data:
//   flutter test integration_test/ui_tour_test.dart -d <simulator>
// It prints "SHOT <name>" when a screen is ready and holds it for a moment,
// so a script beside it can take the simulator's screenshot
// (xcrun simctl io <simulator> screenshot <file>). "SIZE large" and
// "SIZE normal" ask that script to change the simulator's text size.
// Everything shown is invented demo data.
import 'dart:async';
import 'dart:io';

import 'package:coinbree/data/backup_file.dart';
import 'package:coinbree/data/demo_data.dart';
import 'package:coinbree/main.dart' as app;
import 'package:coinbree/security/device_auth.dart';
import 'package:coinbree/ui/app_scope.dart';
import 'package:coinbree/ui/first_run/first_run_screen.dart';
import 'package:coinbree/ui/settings/restore_screen.dart';
import 'package:coinbree/ui/shell/app_shell.dart';
import 'package:coinbree/ui/transactions/transactions_screen.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import 'lock_setup.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('UI tour', (tester) async {
    // On macOS it would open the library of whoever is logged in.
    if (Platform.isMacOS) {
      markTestSkipped('would open the real library of this Mac user');
      return;
    }
    tester.platformDispatcher.semanticsEnabledTestValue = false;
    addTearDown(tester.platformDispatcher.clearSemanticsEnabledTestValue);

    Future<void> settle([int ms = 600]) async {
      for (var i = 0; i < ms ~/ 100; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> hold() async {
      await Future<void>.delayed(const Duration(milliseconds: 2500));
      await tester.pump();
    }

    Future<void> shot(String name) async {
      await settle(800);
      debugPrint('SHOT $name');
      await hold();
    }

    Future<bool> tap(Finder f) async {
      for (var i = 0; i < 20 && f.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      // A lazily built list has not made a row that is off screen yet.
      // It may be above or below what is shown.
      for (final step in [-200.0, 200.0]) {
        if (f.evaluate().isNotEmpty) break;
        try {
          await tester.scrollUntilVisible(
            f,
            step,
            maxScrolls: 20,
            scrollable: find
                .byWidgetPredicate(
                  (w) =>
                      w is Scrollable && w.axisDirection == AxisDirection.down,
                )
                .hitTestable()
                .last,
          );
        } on StateError {
          // Not this way.
        }
      }
      if (f.evaluate().isEmpty) {
        final seen = [
          for (final e in find.byType(Text).hitTestable().evaluate())
            (e.widget as Text).data,
        ].whereType<String>().take(12);
        debugPrint('MISS $f; on screen: ${seen.join(' | ')}');
        return false;
      }
      await tester.ensureVisible(f.first);
      await settle(300);
      await tester.tap(f.first, warnIfMissed: false);
      await settle(900);
      return true;
    }

    Future<void> back() async {
      final b = find.byType(BackButton);
      if (b.evaluate().isNotEmpty) {
        await tap(b);
      } else {
        final close = find.byTooltip('Close');
        if (close.evaluate().isNotEmpty) {
          await tap(close);
        } else {
          await tester.pageBack();
          await settle(900);
        }
      }
    }

    // A system back closes the top sheet or dialog, whatever its height.
    Future<void> dismissSheet() async {
      await tester.binding.handlePopRoute();
      await settle(900);
    }

    Future<bool> destination(String label) => tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(label),
      ),
    );

    Future<bool> setting(String title) => tap(find.text(title));

    Future<void> password() async {
      await tester.enterText(
        find.widgetWithText(TextField, 'Password'),
        'device-test-pass',
      );
      await tap(find.widgetWithText(FilledButton, 'Continue'));
    }

    // First run, the empty screens, then the demo data beside the first
    // account.
    await app.runCoinBree(auth: NoDeviceAuth());
    await passLockSetup(tester);
    for (
      var i = 0;
      i < 40 && find.byType(FirstRunScreen).evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await shot('first-run');
    if (await tap(find.text('No, this is my first'))) {
      await shot('first-run-form');
    }
    final services = AppScope.read(tester.element(find.byType(FirstRunScreen)));
    await tester.enterText(find.widgetWithText(TextField, 'Currency'), 'USD');
    await tester.enterText(
      find.widgetWithText(TextField, 'First account'),
      'Cash',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await settle();
    await tap(find.widgetWithText(FilledButton, 'Start'));
    for (var i = 0; i < 40 && find.byType(AppShell).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await shot('light-empty-home');
    await destination('Transactions');
    await shot('light-empty-transactions');
    await destination('Insights');
    await shot('light-empty-insights');
    await destination('Home');
    await seedDemoData(
      services,
      today: DateTime.now().toIso8601String().substring(0, 10),
      evenWithAccounts: true,
    );
    await settle(2000);

    Future<void> mainScreens(String tag) async {
      await destination('Home');
      await shot('$tag-home');
      await tester.drag(find.byType(ListView).first, const Offset(0, -700));
      await shot('$tag-home-scrolled');
      // Scrolling down hides the + button; scrolling back up shows it.
      await tester.drag(find.byType(ListView).first, const Offset(0, 700));
      await settle();
      await tap(find.byTooltip('Add'));
      for (final k in ['1', '2', '5', '0']) {
        await tap(find.byKey(Key('pad-$k')));
      }
      await shot('$tag-entry-sheet');
      if (tag == 'light') {
        // On a phone the keyboard must give the screen back to the pad.
        await tap(find.widgetWithText(TextField, 'Name'));
        await shot('light-entry-keyboard');
        await tap(find.byKey(const Key('amount')));
        final field = tester.widget<TextField>(
          find.widgetWithText(TextField, 'Name'),
        );
        debugPrint('NAME FOCUSED ${field.focusNode?.hasFocus}');
        await shot('light-entry-keyboard-closed');
      }
      await dismissSheet();
      await destination('Transactions');
      await shot('$tag-transactions');
      await destination('Insights');
      await shot('$tag-insights-category');
      await tap(find.text('By name'));
      await shot('$tag-insights-name');
      await tap(find.text('Income and spending'));
      await shot('$tag-insights-months');
      await tap(find.text('By category'));
      await destination('Settings');
      await shot('$tag-settings');
    }

    await mainScreens('light');

    // A transfer, and a search with no match.
    await destination('Home');
    await tap(find.byTooltip('Add'));
    await tap(find.text('Transfer'));
    for (final k in ['5', '0']) {
      await tap(find.byKey(Key('pad-$k')));
    }
    await shot('light-entry-transfer');
    await dismissSheet();
    await destination('Transactions');
    final search = find.descendant(
      of: find.byType(TransactionsScreen),
      matching: find.byType(TextField),
    );
    await tester.enterText(search, 'zzzz');
    await shot('light-transactions-nomatch');
    await tester.enterText(search, '');
    await settle();
    await destination('Settings');

    // Every screen reached from Settings.
    for (final (title, name) in [
      ('Accounts', 'accounts'),
      ('Categories', 'categories'),
      ('Currencies and rates', 'currencies'),
      ('Import from PocketMoney', 'import'),
      ('Backup and export', 'backup'),
      ('Your devices', 'sync'),
      ('App lock', 'app-lock'),
      ('About CoinBree', 'about'),
    ]) {
      if (await setting(title)) {
        await shot('light-$name');
        if (name == 'accounts' && await tap(find.text('Wallet'))) {
          await shot('light-account-form');
          await back();
        }
        if (name == 'backup' &&
            await tap(find.text('Restore from a backup file'))) {
          await shot('light-restore');
          await back();
        }
        if (name == 'sync' &&
            await tap(find.text('Link this device to another'))) {
          await shot('light-link-device');
          if (await tap(find.text('Scan a code'))) {
            await shot('light-scanner');
            await back();
          }
          await back();
        }
        if (name == 'sync' && await tap(find.text('Add a device'))) {
          await password();
          await shot('light-add-device');
          await back();
        }
        if (name == 'currencies' && await tap(find.text('EUR'))) {
          await shot('light-rate-dialog');
          await tap(find.text('Cancel'));
        }
        await back();
      }
    }

    // The restore preview, of a backup of this very install.
    final backup = await buildBackup(services.store, now: DateTime.now());
    final shellContext = tester.element(find.byType(AppShell));
    unawaited(
      Navigator.of(shellContext).push(
        MaterialPageRoute<void>(
          builder: (_) => RestoreScreen(
            choose: () async =>
                XFile.fromData(backup, name: 'coinbree-backup.json'),
          ),
        ),
      ),
    );
    await settle();
    if (await tap(find.text('Choose file'))) {
      await shot('light-restore-preview');
    }
    await back();

    // A transaction's own sheet.
    await destination('Transactions');
    final row = find.descendant(
      of: find.byType(ListView).last,
      matching: find.byType(ListTile),
    );
    if (await tap(row)) {
      await shot('light-edit-entry');
      await dismissSheet();
    }

    // The lock screen.
    final lock = AppScope.read(tester.element(find.byType(AppShell))).lock;
    lock.lockNow();
    await shot('light-lock-screen');
    await tester.enterText(
      find.widgetWithText(TextField, 'Password'),
      'device-test-pass',
    );
    await tap(find.widgetWithText(FilledButton, 'Unlock'));

    // Large text.
    debugPrint('SIZE large');
    await hold();
    await hold();
    await mainScreens('large');
    debugPrint('SIZE normal');
    await hold();

    // Dark.
    await destination('Settings');
    await tap(find.text('Dark'));
    await mainScreens('dark');
    lock.lockNow();
    await shot('dark-lock-screen');
    await tester.enterText(
      find.widgetWithText(TextField, 'Password'),
      'device-test-pass',
    );
    await tap(find.widgetWithText(FilledButton, 'Unlock'));
    // Let the keyboard finish closing before the test ends: tearing the
    // app down mid-animation once tripped a dialog padding assertion.
    await settle(2000);
    debugPrint('TOUR DONE');
  }, timeout: const Timeout(Duration(minutes: 15)));
}
