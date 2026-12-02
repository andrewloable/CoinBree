import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/startup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  late AppServices s;

  /// The app on Currencies and rates, with Cash in PHP (the oldest, so the
  /// main currency) and, unless [single], accounts in USD and EUR.
  Future<void> open(WidgetTester tester, {bool single = false}) async {
    tester.view.physicalSize = const Size(600, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s = (await tester.runAsync(() async {
      final s = await testServices();
      if (!single) {
        for (final c in ['USD', 'EUR']) {
          // Account IDs are ordered by the real millisecond.
          await Future<void>.delayed(const Duration(milliseconds: 3));
          await s.accounts.create(name: c, type: AccountType.bank, currency: c);
        }
      }
      return s;
    }))!;
    await tester.pumpWidget(testApp(s));
    await settle(tester);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await settle(tester);
    await tester.tap(find.text('Currencies and rates'));
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.runAsync(() => s.engine.stop());
    await settle(tester);
    await closeApp(tester, s);
  }

  Finder tile(String code) => find.widgetWithText(ListTile, code);

  FilledButton save(WidgetTester tester) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'));

  Future<String?> storedRate(WidgetTester tester, String code) =>
      tester.runAsync<String?>(
        () async =>
            (await s.store.read('currency', code))?.row['rate'] as String?,
      );

  testWidgets('the main currency is listed first and marked', (tester) async {
    await open(tester);
    final tiles = tester.widgetList<ListTile>(
      find.descendant(
        of: find.byType(ListView),
        matching: find.byType(ListTile),
      ),
    );
    expect((tiles.first.title! as Text).data, 'PHP');
    expect((tiles.first.subtitle! as Text).data, 'Main currency');
    expect(
      find.text('Rates are typed in by you. CoinBree never fetches them.'),
      findsOneWidget,
    );
    await close(tester);
  });

  testWidgets('a currency with no rate says so', (tester) async {
    await open(tester);
    final noRate = find.descendant(
      of: tile('USD'),
      matching: find.text('No rate'),
    );
    expect(noRate, findsOneWidget);
    final context = tester.element(noRate);
    expect(
      tester.widget<Text>(noRate).style?.color,
      Theme.of(context).colorScheme.error,
    );
    expect(find.text('No rate'), findsNWidgets(2));
    await close(tester);
  });

  testWidgets('typing a rate stores it and shows it', (tester) async {
    await open(tester);
    await tap(tester, tile('USD'));
    expect(find.text('How many PHP is 1 USD worth?'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '56.50');
    await tester.pump();
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect(find.text('1 USD = 56.5 PHP'), findsOneWidget);
    expect(await storedRate(tester, 'USD'), '56.5');
    await close(tester);
  });

  testWidgets('Save is disabled for text that is not a rate', (tester) async {
    await open(tester);
    await tap(tester, tile('USD'));
    for (final bad in ['0', 'abc', '']) {
      await tester.enterText(find.byType(TextField), bad);
      await tester.pump();
      expect(save(tester).onPressed, isNull, reason: bad);
    }
    await tester.enterText(find.byType(TextField), '56,5');
    await tester.pump();
    expect(save(tester).onPressed, isNotNull);
    await close(tester);
  });

  testWidgets('Remove rate clears it', (tester) async {
    await open(tester);
    await tester.runAsync(() => s.currencies.setRate('USD', '56.5'));
    await settle(tester);
    expect(find.text('1 USD = 56.5 PHP'), findsOneWidget);
    await tap(tester, tile('USD'));
    await tap(tester, find.text('Remove rate'));
    expect(find.text('1 USD = 56.5 PHP'), findsNothing);
    expect(find.text('No rate'), findsNWidgets(2));
    expect(await storedRate(tester, 'USD'), '');
    await close(tester);
  });

  testWidgets('changing the main currency asks first and clears every rate', (
    tester,
  ) async {
    await open(tester);
    await tester.runAsync(() => s.currencies.setRate('USD', '56.5'));
    await settle(tester);
    const question =
        'Changing the main currency clears every rate, because rates are '
        'measured in the main currency. Continue?';

    await tap(tester, find.text('Change main currency'));
    await tap(tester, find.widgetWithText(SimpleDialogOption, 'USD'));
    expect(find.text(question), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(await tester.runAsync(s.currencies.mainCurrency), 'PHP');
    expect(await storedRate(tester, 'USD'), '56.5');

    await tap(tester, find.text('Change main currency'));
    await tap(tester, find.widgetWithText(SimpleDialogOption, 'USD'));
    await tap(tester, find.text('Continue'));
    expect(await tester.runAsync(s.currencies.mainCurrency), 'USD');
    expect(await storedRate(tester, 'USD'), '');
    expect(
      find.descendant(of: tile('USD'), matching: find.text('Main currency')),
      findsOneWidget,
    );
    expect(find.text('No rate'), findsNWidgets(2), reason: 'PHP and EUR');
    await close(tester);
  });

  testWidgets('with one currency the screen explains no rate is needed', (
    tester,
  ) async {
    await open(tester, single: true);
    expect(
      find.text(
        'All your accounts use PHP. Rates are needed only when you have more '
        'than one currency.',
      ),
      findsOneWidget,
    );
    expect(find.text('Change main currency'), findsNothing);
    await close(tester);
  });

  testWidgets('the main currency is marked', (tester) async {
    await open(tester);
    expect(
      find.descendant(
        of: tile('PHP'),
        matching: find.byIcon(Icons.star_outline),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tile('PHP'), matching: find.text('Main currency')),
      findsOneWidget,
    );
    await close(tester);
  });

  testWidgets('currencies explain the total', (tester) async {
    await open(tester);
    expect(
      find.textContaining('Your total is shown in your main currency'),
      findsOneWidget,
    );
    await close(tester);
  });

  testWidgets('the rate field names the main currency', (tester) async {
    await open(tester);
    await tester.tap(tile('USD'));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.decoration!.suffixText, 'PHP');
    await close(tester);
  });
}
