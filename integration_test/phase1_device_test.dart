// The Phase 1 device check, driven on a real device:
// flutter test integration_test/phase1_device_test.dart -d <device id>
// It expects CoinBree with no data on the device (first run).
import 'package:coinbree/main.dart' as app;
import 'package:coinbree/security/device_auth.dart';
import 'package:coinbree/ui/start_failure_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import 'lock_setup.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Phase 1 on this device', (tester) async {
    // An accessibility client on the Mac can turn semantics on part way
    // through, which the end-of-test check reports as a leaked handle.
    tester.platformDispatcher.semanticsEnabledTestValue = false;
    addTearDown(tester.platformDispatcher.clearSemanticsEnabledTestValue);
    debugPrint('STEP calling main');
    await app.runCoinBree(auth: NoDeviceAuth());
    await passLockSetup(tester);
    debugPrint('STEP main returned');
    // Start-up opens the keychain and the database: wait for the first screen.
    const fresh = 'No, this is my first';
    for (var i = 0; i < 40 && find.text(fresh).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    await tester.pumpAndSettle();
    // First run asks whether another device is in use: this one is the first.
    if (find.text(fresh).evaluate().isNotEmpty) {
      await tester.tap(find.text(fresh));
      await tester.pumpAndSettle();
    }
    expect(find.byType(StartFailureScreen), findsNothing);

    final narrow =
        tester.view.physicalSize.width / tester.view.devicePixelRatio < 600;
    var actions = 0;

    Future<void> tap(Finder f) async {
      // The real keyboard moves the layout while it slides away: close it
      // and let it settle, or the tap lands beside the button.
      if (FocusManager.instance.primaryFocus?.context?.widget is EditableText) {
        FocusManager.instance.primaryFocus!.unfocus();
        await tester.pumpAndSettle(const Duration(milliseconds: 600));
      }
      await tester.ensureVisible(f);
      await tester.tap(f);
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
    }

    // A row low on Home can sit under the snack bar or the + button: clear
    // the bar and bring the row to the middle before tapping it.
    Future<void> tapRow(Finder f) async {
      for (final m in find.byType(ScaffoldMessenger).evaluate()) {
        (m as StatefulElement).state is ScaffoldMessengerState
            ? (m.state as ScaffoldMessengerState).removeCurrentSnackBar()
            : null;
      }
      await tester.pumpAndSettle();
      await Scrollable.ensureVisible(tester.element(f), alignment: 0.4);
      await tester.pumpAndSettle();
      await tap(f);
    }

    Future<void> amount(String text) async {
      if (narrow) {
        for (final k in text.split('')) {
          await tap(find.byKey(Key('pad-${k == '.' ? 'Decimal point' : k}')));
        }
      } else {
        await tester.enterText(find.byKey(const Key('amount-field')), text);
        await tester.pumpAndSettle();
      }
    }

    Future<void> plus() => tap(find.byTooltip('Add'));
    Future<void> save() => tap(find.widgetWithText(FilledButton, 'Save'));
    Future<void> name(String n) async {
      await tester.enterText(find.widgetWithText(TextField, 'Name'), n);
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
    }

    Future<void> home() => tap(find.byIcon(Icons.home_outlined));

    // First run.
    expect(
      find.text('Start'),
      findsOneWidget,
      reason: 'expects a device with no data',
    );
    await tester.enterText(find.widgetWithText(TextField, 'Currency'), 'PHP');
    await tester.enterText(
      find.widgetWithText(TextField, 'First account'),
      'Cash',
    );
    await tester.pumpAndSettle();
    await tap(find.text('Start'));
    expect(find.widgetWithText(AppBar, 'Home'), findsOneWidget);

    // A first named expense, so that a chip exists.
    await plus();
    await amount('100');
    await name('Lunch');
    await save();

    // Four actions: +, the amount, a chip, Save.
    actions = 0;
    await plus();
    actions++;
    await amount('250');
    actions++;
    await tap(find.widgetWithText(ActionChip, 'Lunch'));
    actions++;
    await save();
    actions++;
    expect(actions, 4);

    // An income.
    await plus();
    await tap(find.text('Income'));
    await amount('1000');
    await name('Salary');
    await save();

    // A second account, then a transfer.
    await tap(find.byIcon(Icons.settings_outlined));
    await tap(find.widgetWithText(ListTile, 'Accounts'));
    await tap(find.text('Add account'));
    debugPrint(
      'STEP account form open: ${find.widgetWithText(TextField, 'Name').evaluate().length} name fields',
    );
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Bank');
    await tester.enterText(find.widgetWithText(TextField, 'Currency'), 'PHP');
    await tester.pumpAndSettle();
    // The account form is only the way to a second account here; press its
    // Save directly, because on iOS the page's slide-in moves the button
    // under a test tap. With the keyboard open on Android it is not built
    // yet: close the keyboard and scroll to it first.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle(const Duration(milliseconds: 600));
    final saveButton = find.widgetWithText(FilledButton, 'Save');
    await tester.scrollUntilVisible(
      saveButton,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    tester.widget<FilledButton>(saveButton).onPressed!();
    await tester.pumpAndSettle(const Duration(seconds: 1));
    debugPrint(
      'STEP after save: Bank tiles ${find.widgetWithText(ListTile, 'Bank').evaluate().length}, '
      'save buttons ${find.widgetWithText(FilledButton, 'Save').evaluate().length}',
    );
    for (
      var i = 0;
      i < 3 && find.byIcon(Icons.home_outlined).evaluate().isEmpty;
      i++
    ) {
      await tester.pageBack();
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
    }
    await home();
    await plus();
    debugPrint(
      'STEP sheet open, Transfer segments ${find.text('Transfer').evaluate().length}',
    );
    await tap(find.text('Transfer'));
    debugPrint(
      'STEP after Transfer: pick-to ${find.byKey(const Key('pick-to')).evaluate().length}, From ${find.textContaining('From ').evaluate().length}',
    );
    await amount('300');
    await tap(find.byKey(const Key('pick-to')));
    await tap(find.widgetWithText(ListTile, 'Bank').last);
    await save();

    // An edit: the first Lunch from 100 to 120.
    await tapRow(find.widgetWithText(ListTile, '-₱100.00'));
    if (narrow) {
      for (var i = 0; i < 6; i++) {
        await tap(find.byKey(const Key('pad-Backspace')));
      }
    }
    await amount('120');
    await tap(find.widgetWithText(FilledButton, 'Save changes'));

    // A delete, then Undo.
    await tapRow(find.widgetWithText(ListTile, 'Salary'));
    await tap(find.widgetWithText(TextButton, 'Delete'));
    expect(find.widgetWithText(ListTile, 'Salary'), findsNothing);
    for (var i = 0; i < 12 && find.text('Undo').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    // Let the snack bar finish sliding in before tapping its action.
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    await tap(find.text('Undo'));
    expect(find.widgetWithText(ListTile, 'Salary'), findsOneWidget);

    // Home by hand: Cash -120 -250 +1000 -300 = 330; Bank 300; total 630.
    await home();
    await tester.drag(
      find.byType(ListView).hitTestable().first,
      const Offset(0, 3000),
    );
    await tester.pumpAndSettle();
    expect(find.text('₱630.00'), findsOneWidget, reason: 'the total');
    expect(find.text('₱330.00'), findsOneWidget, reason: 'Cash');
    expect(find.text('₱300.00'), findsWidgets, reason: 'Bank');
    expect(find.text('Income ₱1,000.00'), findsOneWidget);
    expect(find.text('Spending ₱370.00'), findsOneWidget);

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(
        find.text(
          "CoinBree's data is left out of iCloud and computer backups.",
        ),
        findsOneWidget,
      );
    }

    // Keyboard-only entry on a desktop (Cmd+N, amount, Tab, letters, Enter,
    // Enter) is covered by test/ui/entry_keyboard_test.dart: on macOS a text
    // field receives Tab and Return as editing commands, which a test cannot
    // send, and System Events keystrokes need an Accessibility permission.
  });
}
