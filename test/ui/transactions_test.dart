import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/ui/entry/pickers.dart';
import 'package:coinbree/ui/transactions/transactions_screen.dart';
import 'package:coinbree/ui/widgets/money_text.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  late AppServices s;
  late String cash, bank;
  final now = DateTime.now();
  String day(int back) =>
      isoDate(DateTime(now.year, now.month, now.day - back));

  Future<void> open(
    WidgetTester tester, [
    Future<void> Function()? setup,
  ]) async {
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s = (await tester.runAsync(testServices))!;
    await tester.runAsync(() async {
      cash = (await s.accounts.watchAll().first).single.id;
      bank = await s.accounts.create(
        name: 'Bank',
        type: AccountType.bank,
        currency: 'PHP',
      );
      await setup?.call();
    });
    await tester.pumpWidget(testApp(s));
    await settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byIcon(Icons.receipt_long_outlined),
      ),
    );
    await settle(tester);
  }

  Future<String> entry(
    String name, {
    String? date,
    String? account,
    String? category,
  }) => s.txns.addEntry(
    kind: TxnKind.expense,
    amountMinor: 100,
    accountId: account ?? cash,
    name: name,
    categoryId: category,
    date: date ?? day(0),
  );

  TransactionsScreenState state(WidgetTester tester) =>
      tester.state<TransactionsScreenState>(find.byType(TransactionsScreen));

  Finder tile(String name) => find.widgetWithText(ListTile, name);

  /// One jump to the end of the list: a single scroll event.
  Future<void> toEnd(WidgetTester tester) async {
    final list = find.descendant(
      of: find.byType(ListView).last,
      matching: find.byType(Scrollable),
    );
    final pos = tester.state<ScrollableState>(list.first).position;
    pos.jumpTo(pos.maxScrollExtent);
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await settle(tester);
  }

  Future<void> search(WidgetTester tester, String text) async {
    await tester.enterText(
      find.widgetWithText(TextField, 'Search by name'),
      text,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await settle(tester);
  }

  testWidgets('transactions are grouped under day headers', (tester) async {
    await open(tester, () async {
      await entry('today row');
      await entry('yesterday row', date: day(1));
      await entry('old row', date: day(10));
    });
    final older = DateFormat.yMMMEd().format(DateTime.parse(day(10)));
    double y(Finder f) => tester.getTopLeft(f).dy;
    expect(y(find.text('Today')), lessThan(y(tile('today row'))));
    expect(y(tile('today row')), lessThan(y(find.text('Yesterday'))));
    expect(y(find.text('Yesterday')), lessThan(y(tile('yesterday row'))));
    expect(y(tile('yesterday row')), lessThan(y(find.text(older))));
    expect(y(find.text(older)), lessThan(y(tile('old row'))));
    await closeApp(tester, s);
  });

  testWidgets('rows show amounts with MoneyText', (tester) async {
    await open(tester, () async {
      await entry('spent');
    });
    final money = tester.widget<MoneyText>(
      find.descendant(of: tile('spent'), matching: find.byType(MoneyText)),
    );
    expect(money.tone, MoneyTone.spending);
    expect(money.minor, 100);
    await closeApp(tester, s);
  });

  Future<void> many(int n) async {
    for (var i = 0; i < n; i++) {
      await entry('n$i', date: day(0));
    }
  }

  testWidgets('only the first page is loaded at first', (tester) async {
    await open(tester, () => many(120));
    expect(state(tester).limit, 50);
    await closeApp(tester, s);
  });

  testWidgets('scrolling to the end loads the next page', (tester) async {
    await open(tester, () => many(120));
    expect(tile('n0'), findsNothing);
    await toEnd(tester);
    expect(state(tester).limit, 100);
    await toEnd(tester);
    expect(state(tester).limit, 150);
    await toEnd(tester);
    expect(state(tester).limit, 150, reason: 'all 120 are loaded');
    expect(tile('n0'), findsOneWidget, reason: 'the oldest row is reached');
    expect(tile('n0'), findsOneWidget, reason: 'the oldest row is reached');
    await closeApp(tester, s);
  });

  testWidgets('search filters by name after a pause', (tester) async {
    await open(tester, () async {
      await entry('Fuel');
      await entry('Groceries');
    });
    await tester.enterText(
      find.widgetWithText(TextField, 'Search by name'),
      'fuel',
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(tile('Groceries'), findsOneWidget, reason: 'not yet');
    await tester.pump(const Duration(milliseconds: 200));
    await settle(tester);
    expect(tile('Fuel'), findsOneWidget);
    expect(tile('Groceries'), findsNothing);
    await closeApp(tester, s);
  });

  testWidgets('filter by account', (tester) async {
    await open(tester, () async {
      await entry('in cash');
      await entry('in bank', account: bank);
    });
    await tap(tester, find.widgetWithText(ActionChip, 'Account'));
    await tap(tester, find.widgetWithText(ListTile, 'Bank').last);
    expect(tile('in bank'), findsOneWidget);
    expect(tile('in cash'), findsNothing);
    await closeApp(tester, s);
  });

  testWidgets('filter by category', (tester) async {
    await open(tester, () async {
      await entry('food', category: 'starter-food');
      await entry('none');
    });
    await tap(tester, find.widgetWithText(ActionChip, 'Category'));
    await tap(tester, find.widgetWithText(ListTile, 'Food').last);
    expect(tile('food'), findsOneWidget);
    expect(tile('none'), findsNothing);
    await closeApp(tester, s);
  });

  testWidgets('filter by No category', (tester) async {
    await open(tester, () async {
      await entry('food', category: 'starter-food');
      await entry('none');
    });
    await tap(tester, find.widgetWithText(ActionChip, 'Category'));
    await tap(tester, find.widgetWithText(ListTile, 'No category').last);
    expect(tile('none'), findsOneWidget);
    expect(tile('food'), findsNothing);
    await closeApp(tester, s);
  });

  testWidgets('filter by dates', (tester) async {
    await open(tester, () async {
      await entry('recent', date: day(0));
      await entry('old', date: '2020-01-15');
    });
    await tap(tester, find.widgetWithText(ActionChip, 'Dates'));
    // Type the range instead of tapping through months.
    await tap(tester, find.byIcon(Icons.edit_outlined));
    final fields = find.byType(TextField);
    await tester.enterText(
      fields.at(fields.evaluate().length - 2),
      '01/01/2020',
    );
    await tester.enterText(fields.last, '01/31/2020');
    await tap(tester, find.text('OK'));
    expect(tile('old'), findsOneWidget);
    expect(tile('recent'), findsNothing);
    await closeApp(tester, s);
  });

  testWidgets('a set filter shows its value and can be cleared', (
    tester,
  ) async {
    await open(tester, () async {
      await entry('in cash');
      await entry('in bank', account: bank);
    });
    await tap(tester, find.widgetWithText(ActionChip, 'Account'));
    await tap(tester, find.widgetWithText(ListTile, 'Bank').last);
    expect(find.widgetWithText(InputChip, 'Bank'), findsOneWidget);
    await tap(
      tester,
      find.descendant(
        of: find.byType(InputChip),
        matching: find.byIcon(Icons.clear),
      ),
    );
    expect(find.widgetWithText(ActionChip, 'Account'), findsOneWidget);
    expect(tile('in cash'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('day header shows the net total', (tester) async {
    await open(tester, () => entry('spent'));
    final header = find
        .ancestor(of: find.text('Today'), matching: find.byType(Row))
        .first;
    expect(
      find.descendant(of: header, matching: find.text('-₱1.00')),
      findsOneWidget,
    );
    await closeApp(tester, s);
  });

  testWidgets('a full day keeps its total when the page ends after it', (
    tester,
  ) async {
    // 49 today and 2 yesterday: the first page of 50 holds only one of
    // yesterday's. Today's total is shown; yesterday's waits (dayTotals,
    // tested in test/data/day_totals_test.dart).
    await open(tester, () async {
      for (var i = 0; i < 49; i++) {
        await entry('t$i');
      }
      await entry('y1', date: day(1));
      await entry('y2', date: day(1));
    });
    Finder header(String label) =>
        find.ancestor(of: find.text(label), matching: find.byType(Row)).first;
    expect(
      find.descendant(of: header('Today'), matching: find.text('-₱49.00')),
      findsOneWidget,
    );
    await closeApp(tester, s);
  });

  testWidgets('no match offers to clear', (tester) async {
    await open(tester, () => entry('spent'));
    await search(tester, 'zzz');
    await tap(tester, find.widgetWithText(TextButton, 'Clear filters'));
    expect(tile('spent'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('no transactions offers to add one', (tester) async {
    await open(tester);
    await tap(tester, find.widgetWithText(FilledButton, 'Add a transaction'));
    expect(find.widgetWithText(FilledButton, 'Save'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('the filters start at the left edge, with icons', (tester) async {
    await open(tester);
    final field = tester.getRect(
      find.widgetWithText(TextField, 'Search by name'),
    );
    final account = tester.getRect(find.widgetWithText(ActionChip, 'Account'));
    expect(account.left, field.left);
    expect(
      find.descendant(
        of: find.widgetWithText(ActionChip, 'Account'),
        matching: find.byIcon(Icons.account_balance_wallet_outlined),
      ),
      findsOneWidget,
    );
    await closeApp(tester, s);
  });

  testWidgets('Clear removes every filter and the search', (tester) async {
    await open(tester, () async {
      await entry('in cash');
      await entry('in bank', account: bank);
    });
    await search(tester, 'bank');
    await tap(tester, find.widgetWithText(ActionChip, 'Account'));
    await tap(tester, find.widgetWithText(ListTile, 'Bank').last);
    await tap(tester, find.widgetWithText(ActionChip, 'Clear'));
    expect(tile('in cash'), findsOneWidget);
    expect(tile('in bank'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'Clear'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      '',
    );
    await closeApp(tester, s);
  });

  testWidgets('changing the filter starts again from the first page', (
    tester,
  ) async {
    await open(tester, () => many(120));
    await toEnd(tester);
    expect(state(tester).limit, 100);
    await search(tester, 'n1');
    expect(state(tester).limit, 50);
    await closeApp(tester, s);
  });

  testWidgets('the two empty states', (tester) async {
    await open(tester);
    expect(find.text('No transactions yet'), findsOneWidget);
    await search(tester, 'zzz');
    expect(find.text('Nothing matches'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('the list updates when a transaction is added', (tester) async {
    await open(tester);
    await tester.runAsync(() => entry('new one'));
    await settle(tester);
    expect(tile('new one'), findsOneWidget);
    await closeApp(tester, s);
  });
}
