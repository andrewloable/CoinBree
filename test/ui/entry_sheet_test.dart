import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/ui/entry/pickers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  late AppServices s;
  late String cash, bank;
  var taps = 0;

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(400, 800),
    Future<void> Function()? before,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s = (await tester.runAsync(testServices))!;
    await tester.runAsync(() async {
      final list = await s.accounts.watchAll().first;
      cash = list.single.id;
      bank = await s.accounts.create(
        name: 'Bank',
        type: AccountType.bank,
        currency: 'PHP',
      );
      await before?.call();
    });
    await tester.pumpWidget(testApp(s));
    await tester.pumpAndSettle();
    taps = 0;
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    taps++;
    await tester.tap(f);
    await settle(tester);
  }

  Future<void> plus(WidgetTester tester) async {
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

  Future<List<TxnRow>> rows(WidgetTester tester) async =>
      (await tester.runAsync(() => s.db.select(s.db.txn).get()))!;

  Future<void> earlier(
    String name, {
    TxnKind kind = TxnKind.expense,
    String? account,
    String? category,
  }) => s.txns.addEntry(
    kind: kind,
    amountMinor: 1,
    accountId: account ?? cash,
    name: name,
    categoryId: category,
    date: todayIso(),
  );

  bool saveEnabled(WidgetTester tester) =>
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
          .onPressed !=
      null;

  TxnKind shownKind(WidgetTester tester) => tester
      .widget<SegmentedButton<TxnKind>>(find.byType(SegmentedButton<TxnKind>))
      .selected
      .single;

  testWidgets('the + button opens the sheet on Expense with the number pad', (
    tester,
  ) async {
    await open(tester);
    await plus(tester);
    expect(shownKind(tester), TxnKind.expense);
    expect(find.byKey(const Key('number-pad')), findsOneWidget);
    expect(saveEnabled(tester), isFalse);
    await closeApp(tester, s);
  });

  testWidgets('four actions record an expense', (tester) async {
    await open(
      tester,
      before: () => earlier('Groceries', category: 'starter-groceries'),
    );
    final before = (await rows(tester)).length;
    taps = 0;
    await plus(tester);
    await pad(tester, '250');
    await tap(tester, find.widgetWithText(ActionChip, 'Groceries'));
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect(taps, 6, reason: '+, three digits, one chip, Save');
    final all = await rows(tester);
    expect(all, hasLength(before + 1));
    final r = all.firstWhere((r) => r.amountMinor == 25000);
    expect(
      (r.kind, r.name, r.accountId, r.categoryId, r.date),
      ('expense', 'Groceries', cash, 'starter-groceries', todayIso()),
    );
    expect(find.text('Saved'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets(
    'tapping a name fills its category, account and direction and saves nothing',
    (tester) async {
      await open(
        tester,
        before: () => earlier(
          'Salary',
          kind: TxnKind.income,
          account: bank,
          category: 'starter-income',
        ),
      );
      await plus(tester);
      await pad(tester, '5');
      await tap(tester, find.widgetWithText(ActionChip, 'Salary'));
      expect(shownKind(tester), TxnKind.income);
      expect(find.widgetWithText(OutlinedButton, 'Bank'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Income'), findsOneWidget);
      expect(find.text('₱5'), findsOneWidget);
      expect(await rows(tester), hasLength(1));
      await closeApp(tester, s);
    },
  );

  testWidgets('a new name saves with no category and is suggested next time', (
    tester,
  ) async {
    await open(tester);
    await plus(tester);
    await pad(tester, '250');
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Haircut');
    await settle(tester);
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    final r = (await rows(tester)).single;
    expect((r.name, r.categoryId), ('Haircut', null));
    await plus(tester);
    expect(find.widgetWithText(ActionChip, 'Haircut'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('typing filters the chips', (tester) async {
    await open(
      tester,
      before: () async {
        await earlier('Groceries');
        await earlier('Fuel');
      },
    );
    await plus(tester);
    expect(find.byType(ActionChip), findsNWidgets(2));
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'fu');
    await settle(tester);
    expect(find.widgetWithText(ActionChip, 'Fuel'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'Groceries'), findsNothing);
    await closeApp(tester, s);
  });

  testWidgets('Undo removes the transaction', (tester) async {
    await open(tester);
    await plus(tester);
    await pad(tester, '7');
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    await tap(tester, find.text('Undo'));
    expect((await rows(tester)).single.deleted, isTrue);
    final latest = (await tester.runAsync(
      () => s.queries.watchLatest(5).first,
    ))!;
    expect(latest, isEmpty);
    await closeApp(tester, s);
  });

  testWidgets('the pad builds the amount', (tester) async {
    await open(tester);
    await plus(tester);
    await pad(tester, '12.5');
    await tap(tester, find.byKey(const Key('pad-Backspace')));
    await pad(tester, '7');
    expect(find.text('₱12.7'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('Save is disabled with no amount and enabled with one', (
    tester,
  ) async {
    await open(tester);
    await plus(tester);
    expect(saveEnabled(tester), isFalse);
    await pad(tester, '1');
    expect(saveEnabled(tester), isTrue);
    await closeApp(tester, s);
  });

  testWidgets('changing the account, the date and the category', (
    tester,
  ) async {
    await open(tester);
    await plus(tester);
    await pad(tester, '3');
    await tap(tester, find.byKey(const Key('pick-account')));
    await tap(tester, find.widgetWithText(ListTile, 'Bank').last);
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    await tap(tester, find.byKey(const Key('pick-date')));
    if (yesterday.month != now.month) {
      await tap(tester, find.byTooltip('Previous month'));
    }
    await tap(
      tester,
      find
          .descendant(
            of: find.byType(Dialog),
            matching: find.text('${yesterday.day}'),
          )
          .first,
    );
    await tap(tester, find.text('OK'));
    await tap(tester, find.byKey(const Key('pick-category')));
    await tap(tester, find.widgetWithText(ListTile, 'Food').last);
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    final r = (await rows(tester)).single;
    expect(
      (r.accountId, r.date, r.categoryId),
      (bank, isoDate(yesterday), 'starter-food'),
    );
    await closeApp(tester, s);
  });

  testWidgets('choosing No category clears it', (tester) async {
    await open(tester);
    await plus(tester);
    await pad(tester, '3');
    await tap(tester, find.byKey(const Key('pick-category')));
    await tap(tester, find.widgetWithText(ListTile, 'Food').last);
    expect(find.widgetWithText(OutlinedButton, 'Food'), findsOneWidget);
    await tap(tester, find.byKey(const Key('pick-category')));
    await tap(tester, find.widgetWithText(ListTile, 'No category').last);
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect((await rows(tester)).single.categoryId, isNull);
    await closeApp(tester, s);
  });

  testWidgets('a wide window uses a text field and no pad', (tester) async {
    await open(tester, size: const Size(1000, 800));
    await plus(tester);
    expect(find.byKey(const Key('number-pad')), findsNothing);
    await tester.enterText(find.byKey(const Key('amount-field')), '250');
    await settle(tester);
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect((await rows(tester)).single.amountMinor, 25000);
    await closeApp(tester, s);
  });
}
