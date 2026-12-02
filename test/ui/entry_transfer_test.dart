import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/ui/entry/entry_sheet.dart';
import 'package:coinbree/ui/entry/pickers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  late AppServices s;
  late String cash, bank, dollars;

  // The type switch scrolls sideways when its labels do not fit (the test
  // font is much wider than a real one), so bring the target into view.
  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await settle(tester);
  }

  Future<void> open(
    WidgetTester tester, {
    bool oneAccount = false,
    bool lunch = false,
  }) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s = (await tester.runAsync(testServices))!;
    await tester.runAsync(() async {
      cash = (await s.accounts.watchAll().first).single.id;
      await s.accounts.update(cash, openingBalanceMinor: 100000);
      if (!oneAccount) {
        bank = await s.accounts.create(
          name: 'Bank',
          type: AccountType.bank,
          currency: 'PHP',
        );
        dollars = await s.accounts.create(
          name: 'Dollars',
          type: AccountType.bank,
          currency: 'USD',
        );
      }
      if (lunch) {
        await s.txns.addEntry(
          kind: TxnKind.expense,
          amountMinor: 1,
          accountId: cash,
          name: 'Lunch',
          date: todayIso(),
        );
      }
    });
    await tester.pumpWidget(testApp(s));
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Add'));
  }

  Future<void> pad(WidgetTester tester, String keys) async {
    for (final k in keys.split('')) {
      await tap(
        tester,
        find.byKey(Key('pad-${k == '.' ? 'Decimal point' : k}')),
      );
    }
  }

  Future<void> toTransfer(WidgetTester tester) =>
      tap(tester, find.text('Transfer'));
  Future<void> pickTo(WidgetTester tester, String name) async {
    await tap(tester, find.byKey(const Key('pick-to')));
    await tap(tester, find.widgetWithText(ListTile, name).last);
  }

  Future<List<TxnRow>> rows(WidgetTester tester) async =>
      (await tester.runAsync(() => s.db.select(s.db.txn).get()))!;
  Future<int> balance(WidgetTester tester, String id) async =>
      (await tester.runAsync(() => s.accounts.byId(id)))!.balanceMinor;
  bool saveEnabled(WidgetTester tester) =>
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
          .onPressed !=
      null;
  Future<void> save(WidgetTester tester) =>
      tap(tester, find.widgetWithText(FilledButton, 'Save'));

  testWidgets('Transfer is disabled with one account', (tester) async {
    await open(tester, oneAccount: true);
    final seg = tester.widget<SegmentedButton<TxnKind>>(
      find.byType(SegmentedButton<TxnKind>),
    );
    final t = seg.segments.firstWhere((x) => x.value == TxnKind.transfer);
    expect(
      (t.enabled, t.tooltip),
      (false, 'Add a second account to make transfers'),
    );
    await closeApp(tester, s);
  });

  testWidgets('a transfer in one currency asks for one amount', (tester) async {
    await open(tester);
    await toTransfer(tester);
    await pad(tester, '100');
    await pickTo(tester, 'Bank');
    expect(find.byKey(const Key('amount-to')), findsNothing);
    final from = find.byKey(const Key('pick-account'));

    expect(
      find.descendant(of: from, matching: find.text('From Cash')),
      findsOneWidget,
    );
    await save(tester);
    final r = (await rows(tester)).single;
    expect(
      (r.kind, r.amountMinor, r.toAmountMinor),
      ('transfer', 10000, 10000),
    );
    expect(
      (await balance(tester, cash), await balance(tester, bank)),
      (90000, 10000),
    );
    await closeApp(tester, s);
  });

  testWidgets('the To picker leaves out the From account', (tester) async {
    await open(tester);
    await toTransfer(tester);
    await tap(tester, find.byKey(const Key('pick-to')));
    final picker = find.byType(BottomSheet).last;
    expect(
      find.descendant(
        of: picker,
        matching: find.widgetWithText(ListTile, 'Cash'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: picker,
        matching: find.widgetWithText(ListTile, 'Bank'),
      ),
      findsOneWidget,
    );
    await closeApp(tester, s);
  });

  testWidgets('a transfer between currencies asks for both amounts', (
    tester,
  ) async {
    await open(tester);
    await toTransfer(tester);
    await pad(tester, '560');
    await pickTo(tester, 'Dollars');
    expect(find.text('Arrived in Dollars'), findsOneWidget);
    expect(find.text('Left Cash'), findsOneWidget);
    expect(saveEnabled(tester), isFalse);
    expect(find.text('Enter the amount that arrived'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('both amounts are stored and each balance moves by its own', (
    tester,
  ) async {
    await open(tester);
    await toTransfer(tester);
    await pad(tester, '560');
    await pickTo(tester, 'Dollars');
    await tap(tester, find.byKey(const Key('amount-to-tap')));
    await pad(tester, '10');
    await save(tester);
    final r = (await rows(tester)).single;
    expect((r.amountMinor, r.toAmountMinor), (56000, 1000));
    expect(
      (await balance(tester, cash), await balance(tester, dollars)),
      (44000, 1000),
    );
    await closeApp(tester, s);
  });

  testWidgets('the pad changes the amount that was tapped', (tester) async {
    await open(tester);
    await toTransfer(tester);
    await pad(tester, '5');
    await pickTo(tester, 'Dollars');
    await tap(tester, find.byKey(const Key('amount-to-tap')));
    await pad(tester, '7');
    expect(find.text('₱5'), findsOneWidget);
    expect(find.text(r'$7'), findsOneWidget);
    await tap(tester, find.byKey(const Key('amount-tap')));
    await pad(tester, '1');
    expect(find.text('₱51'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('the same account twice cannot be saved', (tester) async {
    await open(tester);
    await toTransfer(tester);
    await pad(tester, '5');
    tester.widget<EntrySheet>(find.byType(EntrySheet)).draft.toAccountId = cash;
    await settle(tester);
    expect(saveEnabled(tester), isFalse);
    expect(find.text('Choose two different accounts'), findsOneWidget);
    await closeApp(tester, s);
  });

  Color? colourOf(WidgetTester tester, String text) =>
      tester.widget<Text>(find.text(text)).style?.color;

  testWidgets('transfer hint is not an error', (tester) async {
    await open(tester);
    await toTransfer(tester);
    await pad(tester, '5');
    final error = Theme.of(tester.element(find.byType(EntrySheet)))
        .colorScheme
        .error;
    expect(find.text('Choose the account it goes to'), findsOneWidget);
    expect(colourOf(tester, 'Choose the account it goes to'), isNot(error));
    await closeApp(tester, s);
  });

  testWidgets('same account is an error', (tester) async {
    await open(tester);
    await toTransfer(tester);
    await pad(tester, '5');
    tester.widget<EntrySheet>(find.byType(EntrySheet)).draft.toAccountId = cash;
    await settle(tester);
    final error = Theme.of(tester.element(find.byType(EntrySheet)))
        .colorScheme
        .error;
    expect(colourOf(tester, 'Choose two different accounts'), error);
    await closeApp(tester, s);
  });

  testWidgets(
    'a transfer hides the category and the chips, and a name is optional',
    (tester) async {
      await open(tester, lunch: true);
      expect(find.byType(ActionChip), findsOneWidget);
      await toTransfer(tester);
      expect(find.byKey(const Key('pick-category')), findsNothing);
      expect(find.byType(ActionChip), findsNothing);
      await pad(tester, '5');
      await pickTo(tester, 'Bank');
      expect(saveEnabled(tester), isTrue);
      await save(tester);
      expect(
        (await rows(tester)).where((r) => r.kind == 'transfer').single.name,
        '',
      );
      await closeApp(tester, s);
    },
  );

  testWidgets(
    'switching back to Expense keeps the amount and brings the chips back',
    (tester) async {
      await open(tester);
      await tester.runAsync(
        () => s.txns.addEntry(
          kind: TxnKind.expense,
          amountMinor: 1,
          accountId: cash,
          name: 'Lunch',
          date: DateTime.now().toIso8601String().substring(0, 10),
        ),
      );
      await tap(tester, find.text('Expense'));
      await settle(tester);
      await toTransfer(tester);
      await pad(tester, '42');
      await tap(tester, find.text('Expense'));
      expect(find.text('₱42'), findsOneWidget);
      expect(find.byKey(const Key('pick-category')), findsOneWidget);
      expect(find.text('Cash'), findsWidgets);
      await closeApp(tester, s);
    },
  );

  testWidgets('Undo removes the transfer', (tester) async {
    await open(tester);
    await toTransfer(tester);
    await pad(tester, '100');
    await pickTo(tester, 'Bank');
    await save(tester);
    await tap(tester, find.text('Undo'));
    expect(
      (await balance(tester, cash), await balance(tester, bank)),
      (100000, 0),
    );
    await closeApp(tester, s);
  });
}
