import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/ui/entry/pickers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  late AppServices s;
  late String cash;

  Future<void> open(
    WidgetTester tester, [
    Future<void> Function()? setup,
  ]) async {
    tester.view.physicalSize = const Size(500, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s = (await tester.runAsync(testServices))!;
    await tester.runAsync(() async {
      cash = (await s.accounts.watchAll().first).single.id;
      await setup?.call();
    });
    await tester.pumpWidget(testApp(s));
    await settle(tester);
  }

  Future<String> account(
    String name,
    String currency,
    int opening, {
    bool inTotal = true,
  }) => s.accounts.create(
    name: name,
    type: AccountType.bank,
    currency: currency,
    openingBalanceMinor: opening,
    inTotal: inTotal,
  );

  Future<String> entry(
    int amount, {
    TxnKind kind = TxnKind.expense,
    String? date,
    String name = 'x',
    String? category,
  }) => s.txns.addEntry(
    kind: kind,
    amountMinor: amount,
    accountId: cash,
    name: name,
    categoryId: category,
    date: date ?? todayIso(),
  );

  testWidgets('one total per currency', (tester) async {
    await open(tester, () async {
      await s.accounts.update(cash, openingBalanceMinor: 10000);
      await account('Bank', 'PHP', 25000);
      await account('Dollars', 'USD', 700);
    });
    expect(find.text('₱350.00'), findsOneWidget);
    expect(find.text(r'$7.00'), findsWidgets);
    expect(find.textContaining('357'), findsNothing);
    await closeApp(tester, s);
  });

  group('the combined total', () {
    Future<void> threeCurrencies(WidgetTester tester, {bool eur = false}) =>
        open(tester, () async {
          await s.accounts.update(cash, openingBalanceMinor: 100000);
          // Account IDs are ordered by the real millisecond: Cash is oldest.
          await Future<void>.delayed(const Duration(milliseconds: 3));
          await account('Dollars', 'USD', 1000);
          if (eur) await account('Euros', 'EUR', 2500);
          await s.currencies.setRate('USD', '56.5');
        });

    testWidgets('Home shows one combined total in the main currency', (
      tester,
    ) async {
      await threeCurrencies(tester);
      expect(find.text('₱1,565.00'), findsOneWidget);
      expect(find.text('no rate'), findsNothing);
      expect(find.text('Add rates'), findsNothing);
      await closeApp(tester, s);
    });

    testWidgets(
      'a currency with no rate is listed under the total with its own amount',
      (tester) async {
        await threeCurrencies(tester, eur: true);
        expect(find.text('₱1,565.00'), findsOneWidget);
        final line = find.widgetWithText(ListTile, 'no rate');
        expect(line, findsOneWidget);
        expect(
          find.descendant(of: line, matching: find.text('€25.00')),
          findsOneWidget,
        );
        expect(find.text('Add rates'), findsOneWidget);
        await tester.tap(find.text('Add rates'));
        await settle(tester);
        expect(
          find.widgetWithText(AppBar, 'Currencies and rates'),
          findsOneWidget,
        );
        await closeApp(tester, s);
      },
    );

    testWidgets('changing a rate changes the total on Home', (tester) async {
      await threeCurrencies(tester);
      await tester.runAsync(() => s.currencies.setRate('USD', '60'));
      await settle(tester);
      expect(find.text('₱1,600.00'), findsOneWidget);
      expect(find.text('₱1,565.00'), findsNothing);
      await closeApp(tester, s);
    });

    testWidgets('with one currency Home shows that total as before', (
      tester,
    ) async {
      await open(tester, () async {
        await s.accounts.update(cash, openingBalanceMinor: 10000);
        await account('Bank', 'PHP', 25000);
      });
      expect(find.text('₱350.00'), findsOneWidget);
      expect(find.text('no rate'), findsNothing);
      expect(find.text('Add rates'), findsNothing);
      await closeApp(tester, s);
    });
  });

  testWidgets(
    'an account left out of the total shows its balance and the note',
    (tester) async {
      await open(tester, () async {
        await s.accounts.update(cash, openingBalanceMinor: 10000);
        await account('Savings', 'PHP', 25000, inTotal: false);
      });
      expect(
        find.text('₱100.00'),
        findsNWidgets(2),
        reason: 'the total and Cash',
      );
      expect(find.text('₱250.00'), findsOneWidget);
      expect(find.text('Bank · Not in total'), findsOneWidget);
      expect(find.text('₱350.00'), findsNothing);
      await closeApp(tester, s);
    },
  );

  testWidgets('each account shows its balance', (tester) async {
    await open(tester, () async {
      await account('Main', 'PHP', 12345);
      await entry(2000);
    });
    expect(find.widgetWithText(ListTile, 'Main'), findsOneWidget);
    expect(find.text('₱123.45'), findsOneWidget);
    expect(find.text('-₱20.00'), findsWidgets);
    await closeApp(tester, s);
  });

  testWidgets('archived accounts are under More accounts', (tester) async {
    await open(tester, () async {
      final old = await account('Old', 'PHP', 0);
      await s.accounts.setArchived(old, true);
    });
    expect(find.text('More accounts'), findsOneWidget);
    expect(find.text('Old'), findsNothing);
    await tester.tap(find.text('More accounts'));
    await settle(tester);
    expect(find.text('Old'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('More accounts is hidden when there are none', (tester) async {
    await open(tester);
    expect(find.text('More accounts'), findsNothing);
    await closeApp(tester, s);
  });

  testWidgets('this month shows income and spending per currency', (
    tester,
  ) async {
    await open(tester, () async {
      await entry(50000, kind: TxnKind.income);
      await entry(20000);
      final last = DateTime.now();
      await entry(999, date: isoDate(DateTime(last.year, last.month, 0)));
    });
    expect(find.text('Income ₱500.00'), findsOneWidget);
    expect(find.text('Spending ₱200.00'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('a transfer changes neither', (tester) async {
    await open(tester, () async {
      final bank = await account('Bank', 'PHP', 0);
      await entry(50000, kind: TxnKind.income);
      await entry(20000);
      await s.txns.addTransfer(
        amountMinor: 1000,
        fromAccountId: cash,
        toAccountId: bank,
        date: todayIso(),
      );
    });
    expect(find.text('Income ₱500.00'), findsOneWidget);
    expect(find.text('Spending ₱200.00'), findsOneWidget);
    expect(find.text('Cash → Bank'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('the latest ten entries are listed, newest first', (
    tester,
  ) async {
    await open(tester, () async {
      final now = DateTime.now();
      for (var i = 0; i < 12; i++) {
        await entry(
          100,
          name: 'n$i',
          date: isoDate(DateTime(now.year, now.month, now.day - 12 + i)),
        );
      }
    });
    final tiles = find.descendant(
      of: find.byType(ListTile),
      matching: find.textContaining(RegExp(r'^n\d+$')),
    );
    final names = [for (final e in tiles.evaluate()) (e.widget as Text).data];
    expect(names, [for (var i = 11; i >= 2; i--) 'n$i']);
    await closeApp(tester, s);
  });

  testWidgets('an entry with a deleted category shows No category', (
    tester,
  ) async {
    await open(tester, () async {
      final c = await s.categories.create(name: 'Temp');
      await entry(100, category: c);
      await s.categories.delete(c);
    });
    expect(find.text('No category · Cash'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('the empty state', (tester) async {
    await open(tester);
    expect(find.text('No transactions yet. Tap + to add one.'), findsOneWidget);
    expect(find.text('Nothing recorded this month'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('Home updates after a save', (tester) async {
    await open(
      tester,
      () => s.accounts.update(cash, openingBalanceMinor: 10000),
    );
    expect(find.text('₱100.00'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Add'));
    await settle(tester);
    for (final k in ['2', '5']) {
      await tester.tap(find.byKey(Key('pad-$k')));
      await settle(tester);
    }
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);
    expect(find.text('₱75.00'), findsNWidgets(2));
    expect(find.text('-₱25.00'), findsOneWidget);
    await closeApp(tester, s);
  });
}
