import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/startup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  late AppServices s;

  Future<void> open(WidgetTester tester, {bool withAccount = false}) async {
    s = (await tester.runAsync(() => testServices(firstRun: true)))!;
    if (withAccount) {
      await tester.runAsync(
        () => s.accounts.create(
          name: 'Cash',
          type: AccountType.cash,
          currency: 'PHP',
        ),
      );
    }
    await tester.pumpWidget(testApp(s));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextField, label);
  bool startEnabled(WidgetTester tester) =>
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Start'))
          .onPressed !=
      null;

  testWidgets('a device with no accounts shows first run', (tester) async {
    await open(tester);
    expect(find.text('Start'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(NavigationRail), findsNothing);
    await closeApp(tester, s);
  });

  testWidgets('Start is disabled for a bad currency', (tester) async {
    await open(tester);
    for (final c in ['PH', 'P1P', '']) {
      await tester.enterText(field('Currency'), c);
      await tester.pump();
      expect(startEnabled(tester), isFalse, reason: c);
    }
    await tester.enterText(field('Currency'), 'PHP');
    await tester.pump();
    expect(startEnabled(tester), isTrue);
    await closeApp(tester, s);
  });

  testWidgets('Start is disabled for an empty account name', (tester) async {
    await open(tester);
    await tester.enterText(field('First account'), '   ');
    await tester.pump();
    expect(startEnabled(tester), isFalse);
    await closeApp(tester, s);
  });

  testWidgets('the currency is upper-cased as typed', (tester) async {
    await open(tester);
    await tester.enterText(field('Currency'), 'php');
    await tester.pump();
    expect(find.text('PHP'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets(
    'Start creates the account and the starter categories and shows Home',
    (tester) async {
      await open(tester);
      await tester.enterText(field('Currency'), 'php');
      await tester.enterText(field('First account'), 'Wallet');
      await tester.tap(find.byType(DropdownButton<AccountType>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bank').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      final accounts = (await tester.runAsync(
        () => s.accounts.watchAll().first,
      ))!;
      expect(accounts.map((a) => (a.name, a.type, a.currency)), [
        ('Wallet', AccountType.bank, 'PHP'),
      ]);
      final cats = (await tester.runAsync(
        () => s.categories.watchAll().first,
      ))!;
      expect(cats, hasLength(10));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Home'), findsOneWidget);
      await closeApp(tester, s);
    },
  );

  testWidgets('a device that already has an account skips first run', (
    tester,
  ) async {
    await open(tester, withAccount: true);
    expect(find.text('Start'), findsNothing);
    expect(find.widgetWithText(AppBar, 'Home'), findsOneWidget);
    await closeApp(tester, s);
  });
}
