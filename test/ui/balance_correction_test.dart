import 'package:coinbree/startup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  late AppServices s;
  late String cash;

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await settle(tester);
  }

  /// The page of Cash (PHP, opening balance 1,000.00).
  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(500, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s = (await tester.runAsync(() async {
      final s = await testServices();
      cash = (await s.accounts.watchAll().first).single.id;
      await s.accounts.update(cash, openingBalanceMinor: 100000);
      return s;
    }))!;
    await tester.pumpWidget(testApp(s));
    await settle(tester);
    await tap(tester, find.byIcon(Icons.settings_outlined));
    await tap(tester, find.widgetWithText(ListTile, 'Accounts'));
    await tap(tester, find.widgetWithText(ListTile, 'Cash'));
  }

  final dialogSave = find.descendant(
    of: find.byType(AlertDialog),
    matching: find.widgetWithText(FilledButton, 'Save'),
  );

  Future<int> txnCount(WidgetTester tester) async => (await tester.runAsync(
    () async =>
        (await s.db.select(s.db.txn).get()).where((t) => !t.deleted).length,
  ))!;

  Future<void> enterActual(WidgetTester tester, String text) async {
    await tap(
      tester,
      find.widgetWithText(OutlinedButton, 'Correct the balance'),
    );
    expect(find.text('Recorded: ₱1,000.00'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Actual balance'),
      text,
    );
    await tester.pump();
    await tap(tester, dialogSave);
  }

  testWidgets('the account page corrects the balance, and Undo removes it', (
    tester,
  ) async {
    await open(tester);
    await enterActual(tester, '950.00');
    expect(find.text('Added a balance adjustment of -₱50.00.'), findsOneWidget);
    expect(await txnCount(tester), 1);
    expect(
      (await tester.runAsync(() => s.accounts.byId(cash)))!.balanceMinor,
      95000,
    );
    await tap(tester, find.text('Undo'));
    expect(await txnCount(tester), 0);
    await closeApp(tester, s);
  });

  testWidgets('the recorded amount adds nothing', (tester) async {
    await open(tester);
    await enterActual(tester, '1000');
    expect(find.text('The balance was already right.'), findsOneWidget);
    expect(await txnCount(tester), 0);
    await closeApp(tester, s);
  });

  testWidgets('Save needs an amount; a minus sign is allowed', (tester) async {
    await open(tester);
    await tap(
      tester,
      find.widgetWithText(OutlinedButton, 'Correct the balance'),
    );
    FilledButton save() => tester.widget<FilledButton>(dialogSave);
    for (final (text, ok) in [
      ('', false),
      ('abc', false),
      ('-25.5', true),
      ('12', true),
    ]) {
      await tester.enterText(
        find.widgetWithText(TextField, 'Actual balance'),
        text,
      );
      await tester.pump();
      expect(save().onPressed != null, ok, reason: text);
    }
    await closeApp(tester, s);
  });

  testWidgets('a new account does not offer the button', (tester) async {
    await open(tester);
    await tester.pageBack();
    await settle(tester);
    await tap(tester, find.text('Add account'));
    expect(find.text('Correct the balance'), findsNothing);
    await closeApp(tester, s);
  });
}
