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
      expect(
        find.descendant(
          of: find.byKey(const Key('pick-account')),
          matching: find.text('Bank'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('pick-category')),
          matching: find.text('Income'),
        ),
        findsOneWidget,
      );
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

  testWidgets('the amount is grouped while typing', (tester) async {
    await open(tester);
    await plus(tester);
    await pad(tester, '125000');
    expect(find.text('₱125,000'), findsOneWidget);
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
    expect(
      find.descendant(
        of: find.byKey(const Key('pick-category')),
        matching: find.text('Food'),
      ),
      findsOneWidget,
    );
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

  testWidgets('shows at most six name chips, in one row', (tester) async {
    const names = [
      'Ant',
      'Bee',
      'Cat',
      'Dog',
      'Eel',
      'Fox',
      'Gnu',
      'Hen',
      'Owl',
    ];
    await open(
      tester,
      before: () async {
        for (final n in names) {
          await earlier(n);
        }
      },
    );
    await plus(tester);
    final chips = find.byType(ActionChip);
    expect(chips, findsNWidgets(6));
    final tops = {
      for (final e in chips.evaluate())
        tester.getTopLeft(find.byWidget(e.widget)).dy,
    };
    expect(tops, hasLength(1));
    await closeApp(tester, s);
  });

  testWidgets('the detail chips say what they set', (tester) async {
    await open(tester);
    await plus(tester);
    // One row at the real text width: test/ui/text_scale_audit_test.dart.
    final handle = tester.ensureSemantics();
    expect(find.bySemanticsLabel(RegExp('^Account: Cash')), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('^Category: No category')),
      findsOneWidget,
    );
    handle.dispose();
    expect(find.byTooltip('Date'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('the sheet can be closed', (tester) async {
    await open(tester);
    await plus(tester);
    await pad(tester, '25');
    await tap(tester, find.byTooltip('Close'));
    expect(find.byType(EntrySheet), findsNothing);
    expect(await rows(tester), isEmpty);
    await closeApp(tester, s);
  });

  testWidgets('typing a known name fills its category', (tester) async {
    await open(
      tester,
      before: () => earlier('KCC', category: 'starter-groceries'),
    );
    await plus(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'KCC');
    await settle(tester);
    expect(
      find.descendant(
        of: find.byKey(const Key('pick-category')),
        matching: find.text('Groceries'),
      ),
      findsOneWidget,
    );
    await closeApp(tester, s);
  });

  testWidgets('a new entry is titled New transaction', (tester) async {
    await open(tester);
    await plus(tester);
    expect(find.text('New transaction'), findsOneWidget);
    await closeApp(tester, s);
  });

  group('on a phone the keyboard gives the screen back to the pad', () {
    final name = find.widgetWithText(TextField, 'Name');
    bool nameFocused(WidgetTester tester) =>
        tester.widget<TextField>(name).focusNode!.hasFocus;

    Future<void> typeName(WidgetTester tester, String text) async {
      await tester.showKeyboard(name);
      await tester.enterText(name, text);
      await settle(tester);
    }

    testWidgets('phone: done accepts a name and hides the keyboard', (
      tester,
    ) async {
      await open(tester, before: () => earlier('Lunch'));
      await plus(tester);
      await typeName(tester, 'Lu');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(tester.widget<TextField>(name).controller!.text, 'Lunch');
      expect(nameFocused(tester), isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
      await closeApp(tester, s);
    });

    testWidgets('phone: done with no amount hides the keyboard', (
      tester,
    ) async {
      await open(tester);
      await plus(tester);
      await typeName(tester, 'Taxi');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(await rows(tester), isEmpty);
      expect(nameFocused(tester), isFalse);
      await closeApp(tester, s);
    });

    testWidgets('phone: a tap outside the name hides the keyboard', (
      tester,
    ) async {
      await open(tester);
      await plus(tester);
      await typeName(tester, 'Taxi');
      await tester.tap(find.byKey(const Key('amount')));
      await settle(tester);
      expect(nameFocused(tester), isFalse);
      await closeApp(tester, s);
    });

    testWidgets('phone: a name chip hides the keyboard', (tester) async {
      await open(tester, before: () => earlier('Lunch'));
      await plus(tester);
      await typeName(tester, 'L');
      await tester.tap(find.widgetWithText(ActionChip, 'Lunch'));
      await settle(tester);
      expect(tester.widget<TextField>(name).controller!.text, 'Lunch');
      expect(nameFocused(tester), isFalse);
      await closeApp(tester, s);
    });
  });
}
