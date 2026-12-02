import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/ui/entry/pickers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  late AppServices s;
  late String cash;

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1000, 800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s = (await tester.runAsync(testServices))!;
    await tester.runAsync(() async {
      cash = (await s.accounts.watchAll().first).single.id;
      await s.txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: 1,
        accountId: cash,
        name: 'Groceries',
        categoryId: 'starter-groceries',
        date: todayIso(),
      );
      await s.txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: 1,
        accountId: cash,
        name: 'Gas',
        date: todayIso(),
      );
    });
    await tester.pumpWidget(testApp(s));
    await settle(tester);
  }

  Future<void> ctrlN(WidgetTester tester, {bool meta = false}) async {
    final mod = meta
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    await tester.sendKeyDownEvent(mod);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyUpEvent(mod);
    await settle(tester);
  }

  Future<void> type(WidgetTester tester, String text) async {
    tester.testTextInput.enterText(text);
    await settle(tester);
  }

  Future<void> tab(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await settle(tester);
  }

  Future<void> enter(WidgetTester tester) async {
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
  }

  Future<List<TxnRow>> newRows(WidgetTester tester) async => [
    for (final r in (await tester.runAsync(() => s.db.select(s.db.txn).get()))!)
      if (r.amountMinor != 1) r,
  ];

  Finder dialog() => find.byType(Dialog);
  Finder inDialog(Finder f) => find.descendant(of: dialog(), matching: f);
  String nameText(WidgetTester tester) => tester
      .widget<TextField>(inDialog(find.widgetWithText(TextField, 'Name')))
      .controller!
      .text;

  testWidgets('Ctrl+N opens the entry dialog', (tester) async {
    await open(tester);
    await ctrlN(tester);
    expect(dialog(), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('Cmd+N opens it on macOS', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    await open(tester);
    await ctrlN(tester, meta: true);
    expect(dialog(), findsOneWidget);
    await closeApp(tester, s);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('the amount has the focus', (tester) async {
    await open(tester);
    await ctrlN(tester);
    await type(tester, '250');
    final amount = tester.widget<TextField>(
      find.byKey(const Key('amount-field')),
    );
    expect(amount.controller!.text, '250');
    await closeApp(tester, s);
  });

  testWidgets('Tab moves to the name', (tester) async {
    await open(tester);
    await ctrlN(tester);
    await type(tester, '250');
    await tab(tester);
    await type(tester, 'xyz');
    expect(nameText(tester), 'xyz');
    await closeApp(tester, s);
  });

  testWidgets('Enter accepts the best match and does not save', (tester) async {
    await open(tester);
    await ctrlN(tester);
    await type(tester, '250');
    await tab(tester);
    await type(tester, 'gro');
    await enter(tester);
    expect(nameText(tester), 'Groceries');
    expect(
      inDialog(
        find.descendant(
          of: find.byKey(const Key('pick-account')),
          matching: find.text('Cash'),
        ),
      ),
      findsOneWidget,
    );
    expect(
      inDialog(
        find.descendant(
          of: find.byKey(const Key('pick-category')),
          matching: find.text('Groceries'),
        ),
      ),
      findsOneWidget,
    );
    expect(await newRows(tester), isEmpty);
    expect(dialog(), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('the whole flow by keyboard: a second Enter saves', (
    tester,
  ) async {
    await open(tester);
    await ctrlN(tester);
    await type(tester, '250');
    await tab(tester);
    await type(tester, 'gro');
    await enter(tester);
    await enter(tester);
    final r = (await newRows(tester)).single;
    expect(
      (r.amountMinor, r.name, r.accountId, r.categoryId),
      (25000, 'Groceries', cash, 'starter-groceries'),
    );
    expect(dialog(), findsNothing);
    await closeApp(tester, s);
  });

  testWidgets('Enter with a new name saves it', (tester) async {
    await open(tester);
    await ctrlN(tester);
    await type(tester, '250');
    await tab(tester);
    await type(tester, 'Haircut');
    await enter(tester);
    final r = (await newRows(tester)).single;
    expect((r.name, r.categoryId), ('Haircut', null));
    await closeApp(tester, s);
  });

  testWidgets('Enter does not save while there is a problem', (tester) async {
    await open(tester);
    await ctrlN(tester);
    await tab(tester);
    await type(tester, 'Haircut');
    await enter(tester);
    expect(await newRows(tester), isEmpty);
    expect(dialog(), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('Escape closes without saving', (tester) async {
    await open(tester);
    await ctrlN(tester);
    await type(tester, '250');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(dialog(), findsNothing);
    expect(await newRows(tester), isEmpty);
    await closeApp(tester, s);
  });

  testWidgets('the shortcut does nothing while the dialog is open', (
    tester,
  ) async {
    await open(tester);
    await ctrlN(tester);
    await ctrlN(tester);
    expect(dialog(), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('a narrow window still uses the bottom sheet', (tester) async {
    await open(tester, size: const Size(400, 800));
    await ctrlN(tester);
    expect(dialog(), findsNothing);
    expect(find.byType(BottomSheet), findsOneWidget);
    await closeApp(tester, s);
  });
}
