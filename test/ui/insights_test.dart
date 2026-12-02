import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/money.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/ui/entry/pickers.dart' show isoDate, todayIso;
import 'package:coinbree/ui/insights/donut_chart.dart';
import 'package:coinbree/ui/insights/insights_screen.dart';
import 'package:coinbree/ui/widgets/money_text.dart';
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
    tester.view.physicalSize = const Size(500, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s = (await tester.runAsync(() async {
      final s = await testServices();
      cash = (await s.accounts.watchAll().first).single.id;
      return s;
    }))!;
    if (setup != null) await tester.runAsync(setup);
    await tester.pumpWidget(testApp(s));
    await settle(tester);
    await tester.tap(find.text('Insights'));
    await settle(tester);
  }

  Future<String> spend(
    int amount, {
    String name = 'Lunch',
    String? category,
    String? date,
    String? account,
    TxnKind kind = TxnKind.expense,
  }) => s.txns.addEntry(
    kind: kind,
    amountMinor: amount,
    accountId: account ?? cash,
    name: name,
    categoryId: category,
    date: date ?? todayIso(),
  );

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.tap(f);
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.runAsync(() => s.engine.stop());
    await settle(tester);
    await closeApp(tester, s);
  }

  final insights = find.byType(InsightsScreen);
  Finder inInsights(Finder f) => find.descendant(of: insights, matching: f);

  /// (title, subtitle, trailing) of the list rows under the chart.
  List<(String, String?, String?)> rows(WidgetTester tester) => [
    for (final t in tester.widgetList<ListTile>(
      inInsights(find.byType(ListTile)),
    ))
      (
        (t.title! as Text).data!,
        switch (t.subtitle) {
          final Text x => x.data,
          // An income and spending line: "Income +₱1.00 · Spending -₱2.00".
          final Wrap w => [
            for (final row in w.children)
              tester
                  .widgetList<Text>(
                    find.descendant(
                      of: find.byWidget(row),
                      matching: find.byType(Text),
                    ),
                  )
                  .map((x) => x.data)
                  .join(),
          ].join(' · '),
          _ => null,
        },
        switch (t.trailing) {
          final MoneyText m => formatAmount(m.minor, m.currency),
          final Text x => x.data,
          _ => null,
        },
      ),
  ];

  Future<String> category(String name) => s.categories.create(name: name);

  testWidgets('By category lists each slice with its amount and share', (
    tester,
  ) async {
    await open(tester, () async {
      final food = await category('Food');
      final rent = await category('Rent');
      await spend(2000, category: food);
      await spend(1000, category: food, name: 'Dinner');
      await spend(1000, category: rent, name: 'Rent payment');
      await spend(1000, name: 'Snack');
    });
    expect(rows(tester), [
      ('Total', null, '₱50.00'),
      ('Food', '60%', '₱30.00'),
      ('No category', '20%', '₱10.00'),
      ('Rent', '20%', '₱10.00'),
    ]);
    await close(tester);
  });

  testWidgets('the shares are rounded percents that add up to about 100', (
    tester,
  ) async {
    await open(tester, () async {
      for (final n in ['A', 'B', 'C']) {
        await spend(100, category: await category(n));
      }
    });
    final shares = [
      for (final r in rows(tester).skip(1))
        int.parse(r.$2!.replaceAll('%', '')),
    ];
    expect(shares, [33, 33, 33]);
    expect(shares.fold(0, (a, b) => a + b), inInclusiveRange(99, 101));
    expect(percentOf(1, 3), 33);
    expect(percentOf(2, 3), 67);
    expect(percentOf(1, 2), 50);
    expect(percentOf(1, 0), 0);
    await close(tester);
  });

  testWidgets('the listed amounts add up to the shown total', (tester) async {
    await open(tester, () async {
      await spend(1234, category: await category('Food'));
      await spend(567, category: await category('Fare'));
      await spend(89);
    });
    final r = rows(tester);
    expect(r.first, ('Total', null, '₱18.90'));
    expect([for (final x in r.skip(1)) x.$3], ['₱12.34', '₱5.67', '₱0.89']);
    await close(tester);
  });

  testWidgets('changing the period changes the figures', (tester) async {
    final now = DateTime.now();
    final lastMonth = isoDate(DateTime(now.year, now.month - 1));
    await open(tester, () async {
      await spend(5000);
      await spend(7000, date: lastMonth);
    });
    expect(rows(tester).first.$3, '₱50.00');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Last month'));
    expect(rows(tester).first.$3, '₱70.00');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Last 3 months'));
    expect(rows(tester).first.$3, '₱120.00');
    await close(tester);
  });

  testWidgets('the currency choice appears only with more than one currency', (
    tester,
  ) async {
    await open(tester, () async => spend(5000));
    expect(inInsights(find.widgetWithText(ChoiceChip, 'PHP')), findsNothing);
    await close(tester);
  });

  testWidgets('switching the currency changes the figures', (tester) async {
    await open(tester, () async {
      final usd = await s.accounts.create(
        name: 'Dollars',
        type: AccountType.bank,
        currency: 'USD',
      );
      await spend(5000);
      await spend(700, account: usd, name: 'Coffee');
    });
    expect(find.widgetWithText(ChoiceChip, 'PHP'), findsOneWidget);
    expect(rows(tester).first.$3, '₱50.00');
    await tap(tester, find.widgetWithText(ChoiceChip, 'USD'));
    expect(rows(tester).first.$3, r'$7.00');
    await close(tester);
  });

  testWidgets('no amount of the other currency appears in a view', (
    tester,
  ) async {
    await open(tester, () async {
      final usd = await s.accounts.create(
        name: 'Dollars',
        type: AccountType.bank,
        currency: 'USD',
      );
      await spend(5000);
      await spend(700, account: usd, name: 'Coffee');
    });
    expect(rows(tester), [
      ('Total', null, '₱50.00'),
      ('No category', '100%', '₱50.00'),
    ]);
    expect(inInsights(find.textContaining(r'$')), findsNothing);
    await tap(tester, find.text('By name'));
    expect(rows(tester), [('Lunch', '1 transaction', '₱50.00')]);
    await tap(tester, find.text('Income and spending'));
    expect(inInsights(find.textContaining(r'$')), findsNothing);
    await close(tester);
  });

  testWidgets('tapping a slice opens Transactions filtered to it', (
    tester,
  ) async {
    await open(tester, () async {
      await spend(2000, category: await category('Food'));
      await spend(1000, category: await category('Rent'), name: 'Rent payment');
    });
    await tap(tester, find.widgetWithText(ListTile, 'Food'));
    expect(find.widgetWithText(AppBar, 'Transactions'), findsOneWidget);
    final list = find.byType(ListView).last;
    expect(
      find.descendant(of: list, matching: find.text('Lunch')),
      findsOneWidget,
    );
    expect(find.text('Rent payment'), findsNothing);
    expect(find.text('Food'), findsWidgets, reason: 'the category chip');
    await close(tester);
  });

  testWidgets(
    'By name lists names with amount and count, and Everything else',
    (tester) async {
      await open(tester, () async {
        await spend(100);
        await spend(150);
        for (var i = 1; i <= 21; i++) {
          await spend(i, name: 'Name $i');
        }
      });
      await tap(tester, find.text('By name'));
      final r = rows(tester);
      expect(r.first, ('Lunch', '2 transactions', '₱2.50'));
      expect(r.length, 21);
      expect(r.last, ('Everything else', '2 transactions', '₱0.03'));
      await close(tester);
    },
  );

  testWidgets('tapping a name opens Transactions searching for it', (
    tester,
  ) async {
    await open(tester, () async {
      await spend(100);
      await spend(200, name: 'Fare');
    });
    await tap(tester, find.text('By name'));
    await tap(tester, find.widgetWithText(ListTile, 'Fare'));
    expect(find.widgetWithText(AppBar, 'Transactions'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Fare'), findsOneWidget);
    expect(find.text('Lunch'), findsNothing);
    await close(tester);
  });

  testWidgets('Income and spending starts at the first month with data, '
      'showing at least three', (tester) async {
    await open(tester, () async {
      await spend(5000);
      await spend(9000, kind: TxnKind.income, name: 'Pay');
    });
    await tap(tester, find.text('Income and spending'));
    final r = rows(tester);
    expect(r.length, 3, reason: 'only this month has data');
    expect(r.first.$2, 'Income +₱90.00 · Spending -₱50.00');
    expect(
      find.widgetWithText(ChoiceChip, 'This month'),
      findsNothing,
      reason: 'no period choice here',
    );
    await close(tester);
  });

  testWidgets('a transfer changes none of the three views', (tester) async {
    await open(tester, () async {
      final bank = await s.accounts.create(
        name: 'Bank',
        type: AccountType.bank,
        currency: 'PHP',
      );
      await spend(5000);
      await s.txns.addTransfer(
        amountMinor: 7000,
        fromAccountId: cash,
        toAccountId: bank,
        date: todayIso(),
      );
    });
    expect(rows(tester).first.$3, '₱50.00');
    await tap(tester, find.text('By name'));
    expect(rows(tester), [('Lunch', '1 transaction', '₱50.00')]);
    await tap(tester, find.text('Income and spending'));
    expect(rows(tester).first.$2, 'Income ₱0.00 · Spending -₱50.00');
    await close(tester);
  });

  testWidgets('the empty states', (tester) async {
    await open(tester);
    expect(find.text('No transactions yet'), findsOneWidget);
    await tester.runAsync(() => spend(9000, kind: TxnKind.income, name: 'Pay'));
    await settle(tester);
    expect(find.text('Nothing spent in this period.'), findsOneWidget);
    await tap(tester, find.text('By name'));
    expect(find.text('Nothing spent in this period.'), findsOneWidget);
    await close(tester);
  });

  testWidgets('each chart has a semantic label with its figures', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester, () async {
      await spend(3000, category: await category('Food'));
      await spend(1000);
    });
    expect(
      find.bySemanticsLabel(
        'Spending by category: Food ₱30.00, No category ₱10.00',
      ),
      findsOneWidget,
    );
    await tap(tester, find.text('Income and spending'));
    expect(
      find.bySemanticsLabel(
        RegExp(r'^Income and spending by month: .*spending ₱40\.00$'),
      ),
      findsOneWidget,
    );
    semantics.dispose();
    await close(tester);
  });

  testWidgets('views are tabs', (tester) async {
    await open(tester, () => spend(1000));
    final tabs = tester.widget<TabBar>(find.byType(TabBar));
    expect(tabs.tabs, hasLength(3));
    expect(find.byType(SegmentedButton<Object>), findsNothing);
    await tap(tester, find.text('By name'));
    expect(rows(tester).map((r) => r.$1), contains('Lunch'));
    await close(tester);
  });

  testWidgets('period chips sit in one row', (tester) async {
    await open(tester, () => spend(1000));
    final tops = {
      for (final e in inInsights(find.byType(ChoiceChip)).evaluate())
        tester.getTopLeft(find.byWidget(e.widget)).dy,
    };
    expect(tops, hasLength(1));
    await close(tester);
  });

  testWidgets('list colours match the slices', (tester) async {
    await open(tester, () async {
      await spend(3000, category: await category('Food'));
      await spend(1000);
    });
    final donut = tester.widget<DonutChart>(find.byType(DonutChart));
    final dots = [
      for (final t in tester.widgetList<ListTile>(
        inInsights(find.byType(ListTile)),
      ))
        if (t.leading case final CircleAvatar a) a.backgroundColor,
    ];
    expect(dots, donut.colours);
    await close(tester);
  });

  testWidgets('empty insights invites the first entry', (tester) async {
    await open(tester);
    expect(find.byType(TabBar), findsNothing);
    expect(inInsights(find.byType(ChoiceChip)), findsNothing);
    expect(find.text('No transactions yet'), findsOneWidget);
    await tap(tester, find.widgetWithText(FilledButton, 'Add a transaction'));
    expect(find.widgetWithText(FilledButton, 'Save'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the donut keeps its size on a wide screen', (tester) async {
    await open(tester, () => spend(1000));
    tester.view.physicalSize = const Size(1200, 3000);
    await settle(tester);
    expect(
      tester.getSize(find.byType(DonutChart)).width,
      lessThanOrEqualTo(360),
    );
    await close(tester);
  });

  /// The amount on the line that starts with [words].
  Finder onLine(String words, String amount) => find.descendant(
    of: find.ancestor(of: find.text(words), matching: find.byType(Wrap)).first,
    matching: find.text(amount),
  );

  testWidgets('the year shows what was saved', (tester) async {
    await open(tester, () async {
      await spend(50000);
      await spend(90000, kind: TxnKind.income, name: 'Pay');
    });
    await tap(tester, find.text('Income and spending'));
    expect(find.text('${todayIso().substring(0, 4)} so far'), findsOneWidget);
    expect(onLine('Saved', '₱400.00'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
    await close(tester);
  });

  testWidgets('the year shows overspending', (tester) async {
    await open(tester, () async {
      await spend(50000);
      await spend(10000, kind: TxnKind.income, name: 'Pay');
    });
    await tap(tester, find.text('Income and spending'));
    expect(onLine('Overspent', '₱400.00'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    await close(tester);
  });
}
