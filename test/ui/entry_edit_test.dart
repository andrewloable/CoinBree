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
  late String cash, id;

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await settle(tester);
  }

  Future<void> open(
    WidgetTester tester, [
    Future<void> Function()? setup,
  ]) async {
    tester.view.physicalSize = const Size(500, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s = (await tester.runAsync(testServices))!;
    await tester.runAsync(() async {
      cash = (await s.accounts.watchAll().first).single.id;
      await s.accounts.update(cash, openingBalanceMinor: 100000);
      id = await s.txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: 25000,
        accountId: cash,
        name: 'Groceries',
        categoryId: 'starter-groceries',
        date: todayIso(), //
      );
      await setup?.call();
    });
    await tester.pumpWidget(testApp(s));
    await settle(tester);
  }

  Future<TxnRow> row(WidgetTester tester, [String? which]) async =>
      (await tester.runAsync(() => s.txns.byId(which ?? id)))!;
  Future<List<TxnRow>> rows(WidgetTester tester) async =>
      (await tester.runAsync(() => s.db.select(s.db.txn).get()))!;
  Finder homeTile(String name) => find.widgetWithText(ListTile, name).first;
  Future<void> openGroceries(WidgetTester tester) =>
      tap(tester, homeTile('Groceries'));

  testWidgets('tapping a transaction on Home opens it filled in', (
    tester,
  ) async {
    await open(tester);
    await openGroceries(tester);
    expect(find.text('Edit transaction'), findsOneWidget);
    expect(find.text('₱250.00'), findsWidgets);
    final sheet = find.byType(BottomSheet).last;
    expect(
      find.descendant(of: sheet, matching: find.text('Groceries')),
      findsWidgets,
    );
    expect(
      find.descendant(
        of: sheet,
        matching: find.descendant(
          of: find.byKey(const Key('pick-account')),
          matching: find.text('Cash'),
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: sheet,
        matching: find.descendant(
          of: find.byKey(const Key('pick-date')),
          matching: find.text('Today'),
        ),
      ),
      findsOneWidget,
    );
    expect(find.widgetWithText(TextButton, 'Delete'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Save changes'), findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.byType(ActionChip)),
      findsNothing,
    );
    await closeApp(tester, s);
  });

  testWidgets('tapping a transaction in Transactions opens it too', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, find.byIcon(Icons.receipt_long_outlined));
    await tap(tester, find.widgetWithText(ListTile, 'Groceries').last);
    expect(find.text('Edit transaction'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('saving a change updates the same row', (tester) async {
    await open(tester);
    await openGroceries(tester);
    for (var i = 0; i < 6; i++) {
      await tap(tester, find.byKey(const Key('pad-Backspace')));
    }
    for (final k in ['3', '0', '0']) {
      await tap(tester, find.byKey(Key('pad-$k')));
    }
    await tap(tester, find.widgetWithText(FilledButton, 'Save changes'));
    final all = await rows(tester);
    expect((all.length, all.single.id, all.single.amountMinor), (1, id, 30000));
    expect(find.text('Changes saved'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
    expect(
      (await tester.runAsync(() => s.accounts.byId(cash)))!.balanceMinor,
      70000,
    );
    await closeApp(tester, s);
  });

  testWidgets('changing the kind from expense to income is saved', (
    tester,
  ) async {
    await open(tester);
    await openGroceries(tester);
    await tap(tester, find.text('Income'));
    await tap(tester, find.widgetWithText(FilledButton, 'Save changes'));
    expect((await row(tester)).kind, 'income');
    await closeApp(tester, s);
  });

  testWidgets('editing a transfer shows both accounts and both amounts', (
    tester,
  ) async {
    late String t;
    await open(tester, () async {
      final usd = await s.accounts.create(
        name: 'Dollars',
        type: AccountType.bank,
        currency: 'USD',
      );
      t = await s.txns.addTransfer(
        amountMinor: 56000,
        fromAccountId: cash,
        toAccountId: usd,
        toAmountMinor: 1000,
        name: 'Swap',
        date: todayIso(),
      );
    });
    await tap(tester, homeTile('Swap'));
    final sheet = find.byType(BottomSheet).last;
    expect(
      find.descendant(
        of: find.byKey(const Key('pick-account')),
        matching: find.text('From Cash'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('pick-to')),
        matching: find.text('To Dollars'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('₱560.00')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text(r'$10.00')),
      findsOneWidget,
    );
    expect((await row(tester, t)).toAmountMinor, 1000);
    await closeApp(tester, s);
  });

  Future<void> delete(WidgetTester tester) async {
    await openGroceries(tester);
    await tap(tester, find.widgetWithText(TextButton, 'Delete'));
  }

  testWidgets('Delete removes it and shows Undo', (tester) async {
    await open(tester);
    await delete(tester);
    expect((await row(tester)).deleted, isTrue);
    expect(find.text('Deleted'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Groceries'), findsNothing);
    await closeApp(tester, s);
  });

  testWidgets('Undo brings it back unchanged', (tester) async {
    await open(tester);
    final before = await row(tester);
    await delete(tester);
    await tap(tester, find.text('Undo'));
    final after = await row(tester);
    expect(after.deleted, isFalse);
    expect(after.copyWith(hlc: before.hlc), before);
    expect(find.widgetWithText(ListTile, 'Groceries'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('after 5 seconds the Undo is gone and the row stays deleted', (
    tester,
  ) async {
    await open(tester);
    await delete(tester);
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(find.text('Undo'), findsNothing);
    expect((await row(tester)).deleted, isTrue);
    await closeApp(tester, s);
  });

  testWidgets('delete is set apart and red', (tester) async {
    await open(tester);
    await openGroceries(tester);
    final delete = find.widgetWithText(TextButton, 'Delete');
    final text = tester.widget<Text>(
      find.descendant(of: delete, matching: find.text('Delete')),
    );
    final colour =
        text.style?.color ??
        tester.widget<TextButton>(delete).style?.foregroundColor?.resolve({});
    expect(colour, Theme.of(tester.element(delete)).colorScheme.error);
    expect(
      find.descendant(of: delete, matching: find.byIcon(Icons.delete_outline)),
      findsOneWidget,
    );
    await closeApp(tester, s);
  });

  testWidgets('a new entry has no Delete button', (tester) async {
    await open(tester);
    await tap(tester, find.byTooltip('Add'));
    expect(find.widgetWithText(TextButton, 'Delete'), findsNothing);
    expect(find.text('Edit transaction'), findsNothing);
    expect(find.text('New transaction'), findsOneWidget);
    await closeApp(tester, s);
  });
}
