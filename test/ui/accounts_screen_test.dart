import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/ui/entry/pickers.dart';
import 'package:coinbree/ui/widgets/money_text.dart';
import 'package:coinbree/ui/settings/account_form.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  late AppServices s;
  late String cash;

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.tap(f);
    await settle(tester);
  }

  Future<void> open(
    WidgetTester tester, [
    Future<void> Function()? setup,
  ]) async {
    tester.view.physicalSize = const Size(500, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s = (await tester.runAsync(testServices))!;
    await tester.runAsync(() async {
      cash = (await s.accounts.watchAll().first).single.id;
      await setup?.call();
    });
    await tester.pumpWidget(testApp(s));
    await settle(tester);
    await tap(tester, find.byIcon(Icons.settings_outlined));
    await tap(tester, find.widgetWithText(ListTile, 'Accounts'));
  }

  Future<AccountView> byName(WidgetTester tester, String name) async =>
      (await tester.runAsync(() => s.accounts.watchAll().first))!
          .firstWhere((a) => a.name == name);

  Finder field(String label) => find.widgetWithText(TextField, label);
  bool saveEnabled(WidgetTester tester) =>
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
          .onPressed !=
      null;
  Future<void> addTxn() => s.txns.addEntry(
    kind: TxnKind.expense,
    amountMinor: 500,
    accountId: cash,
    date: todayIso(),
  );

  testWidgets('Settings opens Accounts', (tester) async {
    await open(tester);
    expect(find.widgetWithText(AppBar, 'Accounts'), findsOneWidget);
    expect(find.text('Add account'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('adding an account', (tester) async {
    await open(tester);
    await tap(tester, find.text('Add account'));
    await tester.enterText(field('Name'), 'Savings');
    await tester.enterText(field('Currency'), 'usd');
    await tester.enterText(field('Opening balance'), '1000');
    await settle(tester);
    await tap(tester, find.byType(DropdownButton<AccountType>));
    await tap(tester, find.text('Savings').last);
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    final a = await byName(tester, 'Savings');
    expect(
      (a.type, a.currency, a.openingBalanceMinor, a.inTotal),
      (AccountType.savings, 'USD', 100000, true),
    );
    await closeApp(tester, s);
  });

  testWidgets('a negative opening balance', (tester) async {
    await open(tester);
    await tap(tester, find.text('Add account'));
    await tester.enterText(field('Name'), 'Card');
    await tester.enterText(field('Currency'), 'PHP');
    await tester.enterText(field('Opening balance'), '-50');
    await settle(tester);
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect((await byName(tester, 'Card')).openingBalanceMinor, -5000);
    await closeApp(tester, s);
  });

  testWidgets(
    'Save is disabled for an empty name, a bad currency or a bad balance',
    (tester) async {
      await open(tester);
      await tap(tester, find.text('Add account'));
      Future<void> set(String name, String cur, String bal) async {
        await tester.enterText(field('Name'), name);
        await tester.enterText(field('Currency'), cur);
        await tester.enterText(field('Opening balance'), bal);
        await settle(tester);
      }

      await set('', 'PHP', '1');
      expect(saveEnabled(tester), isFalse);
      await set('A', 'PH', '1');
      expect(saveEnabled(tester), isFalse);
      await set('A', 'PHP', '1.234');
      expect(saveEnabled(tester), isFalse);
      await set('A', 'PHP', '1.23');
      expect(saveEnabled(tester), isTrue);
      await closeApp(tester, s);
    },
  );

  testWidgets('editing an account changes it', (tester) async {
    await open(tester);
    await tap(tester, find.widgetWithText(ListTile, 'Cash'));
    await tester.enterText(field('Name'), 'Wallet');
    await settle(tester);
    await tap(tester, find.byType(Switch));
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    final a = await byName(tester, 'Wallet');
    expect((a.id, a.inTotal), (cash, false));
    await closeApp(tester, s);
  });

  testWidgets('the currency is read-only once the account has transactions', (
    tester,
  ) async {
    await open(tester, addTxn);
    await tap(tester, find.widgetWithText(ListTile, 'Cash'));
    expect(tester.widget<TextField>(field('Currency')).readOnly, isTrue);
    expect(
      find.text(
        'The currency cannot change once the account has transactions.',
      ),
      findsOneWidget,
    );
    await closeApp(tester, s);
  });

  testWidgets('an account with transactions cannot be deleted', (tester) async {
    await open(tester, addTxn);
    await tap(tester, find.widgetWithText(ListTile, 'Cash'));
    final del = tester.widget<ListTile>(
      find.widgetWithText(ListTile, 'Delete'),
    );
    expect(del.enabled, isFalse);
    expect(
      find.text('This account has transactions. Archive it instead.'),
      findsOneWidget,
    );
    await closeApp(tester, s);
  });

  testWidgets('an empty account can be deleted after confirming', (
    tester,
  ) async {
    await open(
      tester,
      () => s.accounts.create(
        name: 'Spare',
        type: AccountType.other,
        currency: 'PHP',
      ),
    );
    await tap(tester, find.widgetWithText(ListTile, 'Spare'));
    await tap(tester, find.widgetWithText(ListTile, 'Delete'));
    expect(find.text('Delete this account?'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(await byName(tester, 'Spare'), isNotNull);
    await tap(tester, find.widgetWithText(ListTile, 'Delete'));
    await tap(tester, find.widgetWithText(TextButton, 'Delete'));
    final names = (await tester.runAsync(() => s.accounts.watchAll().first))!
        .map((a) => a.name);
    expect(names, isNot(contains('Spare')));
    expect(find.widgetWithText(ListTile, 'Spare'), findsNothing);
    await closeApp(tester, s);
  });

  testWidgets(
    'archiving moves the account under Archived, and unarchiving moves it back',
    (tester) async {
      await open(
        tester,
        () => s.accounts.create(
          name: 'Old',
          type: AccountType.other,
          currency: 'PHP',
        ),
      );
      expect(find.text('Archived'), findsNothing);
      await tap(tester, find.widgetWithText(ListTile, 'Old'));
      await tap(tester, find.widgetWithText(ListTile, 'Archive'));
      expect(find.text('Archived'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Archived')).dy,
        lessThan(tester.getTopLeft(find.widgetWithText(ListTile, 'Old')).dy),
      );
      await tap(tester, find.widgetWithText(ListTile, 'Old'));
      await tap(tester, find.widgetWithText(ListTile, 'Unarchive'));
      expect(find.text('Archived'), findsNothing);
      await closeApp(tester, s);
    },
  );

  testWidgets('the list shows each balance', (tester) async {
    await open(tester, () async {
      await s.accounts.update(cash, openingBalanceMinor: 12345);
      await s.accounts.create(
        name: 'Dollars',
        type: AccountType.bank,
        currency: 'USD',
        openingBalanceMinor: 700,
      );
    });
    expect(find.text('₱123.45'), findsOneWidget);
    expect(find.text(r'$7.00'), findsOneWidget);
    expect(find.text('Cash · PHP'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('accounts show type icons and balances', (tester) async {
    await open(tester, () async {
      await s.accounts.create(
        name: 'Piggy',
        type: AccountType.savings,
        currency: 'PHP',
        openingBalanceMinor: 1200,
      );
    });
    expect(find.byIcon(Icons.savings_outlined), findsOneWidget);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Piggy'),
        matching: find.byType(MoneyText),
      ),
      findsOneWidget,
    );
    await closeApp(tester, s);
  });

  testWidgets('the type field is labelled', (tester) async {
    await open(tester);
    await tap(tester, find.widgetWithText(ListTile, 'Cash'));
    expect(find.text('Type'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('delete is red when it can be used', (tester) async {
    await open(tester);
    await tap(tester, find.widgetWithText(ListTile, 'Cash'));
    final error = Theme.of(tester.element(find.byType(AccountForm)))
        .colorScheme
        .error;
    final title = tester.widget<Text>(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Delete'),
        matching: find.text('Delete'),
      ),
    );
    expect(title.style?.color, error);
    await closeApp(tester, s);
  });

  testWidgets('a disabled delete says why', (tester) async {
    await open(tester, addTxn);
    await tap(tester, find.widgetWithText(ListTile, 'Cash'));
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Delete'),
        matching: find.text(
          'This account has transactions. Archive it instead.',
        ),
      ),
      findsOneWidget,
    );
    await closeApp(tester, s);
  });
}
