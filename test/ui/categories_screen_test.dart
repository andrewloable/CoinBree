import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/ui/entry/pickers.dart';
import 'package:coinbree/ui/settings/categories_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

const starterNames = [
  'Food', 'Groceries', 'Transport', 'Bills', 'Housing', 'Health',
  'Shopping', 'Leisure', 'Income', 'Other', //
];

void main() {
  late AppServices s;
  late String cash;

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.tap(f);
    await settle(tester);
  }

  Future<void> toSettings(WidgetTester tester) async {
    await tap(tester, find.byIcon(Icons.settings_outlined));
  }

  Future<void> open(
    WidgetTester tester, [
    Future<void> Function()? setup,
  ]) async {
    tester.view.physicalSize = const Size(500, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s = (await tester.runAsync(testServices))!;
    await tester.runAsync(() async {
      cash = (await s.accounts.watchAll().first).single.id;
      await setup?.call();
    });
    await tester.pumpWidget(testApp(s));
    await settle(tester);
    await toSettings(tester);
    await tap(tester, find.widgetWithText(ListTile, 'Categories'));
  }

  Future<List<String>> names(WidgetTester tester) async => [
    for (final c in (await tester.runAsync(
      () => s.categories.watchAll().first,
    ))!)
      c.name,
  ];

  testWidgets('Settings opens Categories and lists the ten starter ones', (
    tester,
  ) async {
    await open(tester);
    for (final n in starterNames) {
      expect(find.widgetWithText(ListTile, n), findsOneWidget, reason: n);
    }
    await closeApp(tester, s);
  });

  testWidgets('adding a category', (tester) async {
    await open(tester);
    await tap(tester, find.text('Add category'));
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Pets');
    await settle(tester);
    await tap(tester, find.byKey(const Key('swatch-2')));
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    final c = (await tester.runAsync(() => s.categories.watchAll().first))!
        .firstWhere((c) => c.name == 'Pets');
    expect(c.colour, swatches[2]);
    expect(find.widgetWithText(ListTile, 'Pets'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('Save is disabled for an empty name', (tester) async {
    await open(tester);
    await tap(tester, find.text('Add category'));
    final save = find.widgetWithText(FilledButton, 'Save');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Name'), '  ');
    await settle(tester);
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await closeApp(tester, s);
  });

  testWidgets('renaming and recolouring a starter category', (tester) async {
    await open(tester);
    await tap(tester, find.widgetWithText(ListTile, 'Food'));
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Meals');
    await settle(tester);
    await tap(tester, find.byKey(const Key('swatch-11')));
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    final c = (await tester.runAsync(() => s.categories.byId('starter-food')))!;
    expect((c.name, c.colour), ('Meals', swatches[11]));
    await closeApp(tester, s);
  });

  testWidgets('deleting a category asks first and then hides it', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, find.widgetWithText(ListTile, 'Bills'));
    await tap(tester, find.widgetWithText(TextButton, 'Delete'));
    expect(
      find.text(
        'Delete this category? Its transactions stay, with no category.',
      ),
      findsOneWidget,
    );
    await tap(tester, find.text('Cancel'));
    expect(await names(tester), contains('Bills'));
    await tap(tester, find.widgetWithText(TextButton, 'Delete'));
    await tap(tester, find.widgetWithText(TextButton, 'Delete').last);
    expect(await names(tester), isNot(contains('Bills')));
    expect(find.widgetWithText(ListTile, 'Bills'), findsNothing);
    await closeApp(tester, s);
  });

  testWidgets('a transaction of a deleted category shows No category', (
    tester,
  ) async {
    late String t;
    await open(tester, () async {
      t = await s.txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: 4200,
        accountId: cash,
        name: 'Taxi',
        categoryId: 'starter-transport',
        date: todayIso(),
      );
    });
    await tap(tester, find.widgetWithText(ListTile, 'Transport'));
    await tap(tester, find.widgetWithText(TextButton, 'Delete'));
    await tap(tester, find.widgetWithText(TextButton, 'Delete').last);
    await tester.pageBack();
    await settle(tester);
    await tap(tester, find.byIcon(Icons.home_outlined));
    expect(find.text('No category · Cash'), findsOneWidget);
    final row = (await tester.runAsync(() => s.txns.byId(t)))!;
    expect((row.deleted, row.amountMinor), (false, 4200));
    await closeApp(tester, s);
  });

  testWidgets('archiving moves it under Archived and out of the entry picker', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, find.widgetWithText(ListTile, 'Leisure'));
    await tap(tester, find.widgetWithText(TextButton, 'Archive'));
    expect(find.text('Archived'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Archived')).dy,
      lessThan(tester.getTopLeft(find.widgetWithText(ListTile, 'Leisure')).dy),
    );
    await tester.pageBack();
    await settle(tester);
    // The + button is on Home and Transactions only.
    await tap(
      tester,
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Home'),
      ),
    );
    await tap(tester, find.byTooltip('Add'));
    await tap(tester, find.byKey(const Key('pick-category')));
    final picker = find.byType(BottomSheet).last;
    expect(
      find.descendant(
        of: picker,
        matching: find.widgetWithText(ListTile, 'Leisure'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: picker,
        matching: find.widgetWithText(ListTile, 'Food'),
      ),
      findsOneWidget,
    );
    await closeApp(tester, s);
  });

  testWidgets('categories show an edit cue and a larger dot', (tester) async {
    await open(tester);
    final row = find.widgetWithText(ListTile, 'Food');
    expect(
      find.descendant(of: row, matching: find.byIcon(Icons.chevron_right)),
      findsOneWidget,
    );
    final dot = tester.widget<CircleAvatar>(
      find.descendant(of: row, matching: find.byType(CircleAvatar)),
    );
    expect(dot.radius, 12);
    await closeApp(tester, s);
  });

  group('fill in blank categories', () {
    late List<String> blank;

    Future<void> kcc() async {
      Future<String> use({String? category}) => s.txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: 100,
        accountId: cash,
        name: 'KCC',
        categoryId: category,
        date: '2026-11-20',
      );
      await use(category: 'starter-groceries');
      blank = [await use(), await use()];
    }

    Future<List<String?>> blankCategories(WidgetTester tester) async => [
      for (final id in blank)
        (await tester.runAsync(() => s.txns.byId(id)))!.categoryId,
    ];

    testWidgets('it asks first, then fills', (tester) async {
      await open(tester, kcc);
      await tap(tester, find.byTooltip('Fill in blank categories'));
      expect(find.textContaining('KCC'), findsOneWidget);
      expect(find.text('Groceries · 2'), findsOneWidget);
      await tap(tester, find.text('Cancel'));
      expect(await blankCategories(tester), [null, null]);
      await tap(tester, find.byTooltip('Fill in blank categories'));
      await tap(tester, find.text('Fill 2'));
      expect(await blankCategories(tester), [
        'starter-groceries',
        'starter-groceries',
      ]);
      expect(find.text('2 transactions filled'), findsOneWidget);
      await closeApp(tester, s);
    });

    testWidgets('an unticked name is left alone', (tester) async {
      await open(tester, kcc);
      await tap(tester, find.byTooltip('Fill in blank categories'));
      await tap(tester, find.byType(CheckboxListTile));
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Fill 0'))
            .onPressed,
        isNull,
      );
      await closeApp(tester, s);
    });

    testWidgets('with nothing to fill it says so', (tester) async {
      await open(tester);
      await tap(tester, find.byTooltip('Fill in blank categories'));
      expect(
        find.text('Every named transaction already has a category.'),
        findsOneWidget,
      );
      await closeApp(tester, s);
    });
  });
}
