import 'dart:io';

import 'package:coinbree/importing/import_copy.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/ui/settings/import_screen.dart';
import 'package:coinbree/ui/shell/app_shell.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support/standard_pmdb.dart';
import '../support/test_app.dart';

void main() {
  late AppServices s;
  late Directory tmp;
  late String library;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('coinbree-import-ui-');
    library = '${tmp.path}/library.pmdb';
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<void> open(WidgetTester tester, {bool standard = true}) async {
    tester.view.physicalSize = const Size(500, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    if (standard) Std(library);
    s = (await tester.runAsync(testServices))!;
    await tester.pumpWidget(testApp(s));
    await settle(tester);
  }

  Future<void> pushImport(WidgetTester tester) async {
    Navigator.of(tester.element(find.byType(AppShell))).push(
      MaterialPageRoute<void>(
        builder: (_) => ImportScreen(choose: () async => XFile(library)),
      ),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await settle(tester, rounds: 30);
  }

  Future<int> txnCount(WidgetTester tester) async =>
      (await tester.runAsync(() => s.db.select(s.db.txn).get()))!.length;
  bool copyExists() => File(importCopyPath(s.folder)).existsSync();

  testWidgets('Settings opens the import screen', (tester) async {
    await open(tester);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await settle(tester);
    await tester.tap(find.text('Import from PocketMoney'));
    await settle(tester);
    expect(find.text('Choose file'), findsOneWidget);
    expect(find.textContaining('CoinBree only reads it.'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('choosing a file shows the summary and writes nothing', (
    tester,
  ) async {
    await open(tester);
    await pushImport(tester);
    await tap(tester, 'Choose file');
    expect(find.text('Accounts: 3'), findsOneWidget);
    expect(
      find.text('Categories: 1 new, 2 already here'),
      findsOneWidget,
      reason: 'Food and Groceries are starter categories; Food: Lunch is new',
    );
    expect(
      find.text('Transactions: 6 expenses, 1 incomes, 2 transfers'),
      findsOneWidget,
    );
    expect(find.textContaining('From '), findsOneWidget);
    expect(find.text('Rates: 1'), findsOneWidget);
    expect(find.textContaining('Rates that could not be read'), findsNothing);
    expect(await txnCount(tester), 0);
    expect(copyExists(), isFalse);
    await closeApp(tester, s);
  });

  testWidgets('left-out rows are listed', (tester) async {
    await open(tester);
    await pushImport(tester);
    await tap(tester, 'Choose file');
    expect(find.text('Left out or changed'), findsOneWidget);
    expect(find.text('Parts that belong to no transaction: 1'), findsOneWidget);
    expect(
      find.textContaining('Transfers whose other side was missing'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Transactions that had several parts'),
      findsOneWidget,
    );
    await closeApp(tester, s);
  });

  testWidgets('Import adds the rows and reports the count', (tester) async {
    await open(tester);
    await pushImport(tester);
    await tap(tester, 'Choose file');
    await tap(tester, 'Import');
    expect(find.textContaining('Imported. '), findsOneWidget);
    expect(await txnCount(tester), 9);
    expect(copyExists(), isFalse);
    await tap(tester, 'Done');
    expect(find.byType(ImportScreen), findsNothing);
    await closeApp(tester, s);
  });

  testWidgets('importing the same file again offers nothing to import', (
    tester,
  ) async {
    await open(tester);
    await pushImport(tester);
    await tap(tester, 'Choose file');
    await tap(tester, 'Import');
    await tap(tester, 'Done');
    await pushImport(tester);
    await tap(tester, 'Choose file');
    final b = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Nothing to import'),
    );
    expect(b.onPressed, isNull);
    await closeApp(tester, s);
  });

  testWidgets('Cancel leaves everything unchanged', (tester) async {
    await open(tester);
    await pushImport(tester);
    await tap(tester, 'Choose file');
    await tap(tester, 'Cancel');
    expect(find.byType(ImportScreen), findsNothing);
    expect(await txnCount(tester), 0);
    await closeApp(tester, s);
  });

  testWidgets('a file that is not a PocketMoney library shows the message', (
    tester,
  ) async {
    await open(tester, standard: false);
    sqlite3.open(library)
      ..execute('CREATE TABLE notes (t TEXT)')
      ..close();
    await pushImport(tester);
    await tap(tester, 'Choose file');
    expect(find.textContaining('Not a PocketMoney library'), findsOneWidget);
    expect(find.text('Choose file'), findsOneWidget);
    expect(copyExists(), isFalse);
    await closeApp(tester, s);
  });

  testWidgets('any other error shows that nothing was changed', (tester) async {
    await open(tester);
    await tester.runAsync(
      () => s.db.customStatement(
        "CREATE TRIGGER boom BEFORE INSERT ON txn BEGIN SELECT RAISE(ABORT, 'boom'); END",
      ),
    );
    await pushImport(tester);
    await tap(tester, 'Choose file');
    await tap(tester, 'Import');
    expect(
      find.textContaining('The import failed and nothing was changed.'),
      findsOneWidget,
    );
    expect(await txnCount(tester), 0);
    expect(copyExists(), isFalse);
    await closeApp(tester, s);
  });

  testWidgets('choosing nothing stays on the first view', (tester) async {
    await open(tester);
    Navigator.of(tester.element(find.byType(AppShell))).push(
      MaterialPageRoute<void>(
        builder: (_) => ImportScreen(choose: () async => null),
      ),
    );
    await settle(tester);
    await tap(tester, 'Choose file');
    expect(find.text('Choose file'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('import explains itself', (tester) async {
    await open(tester);
    await pushImport(tester);
    expect(
      find.text('Running it again later adds only what is new.'),
      findsOneWidget,
    );
    expect(
      find.text('Brings in your accounts, categories and transactions.'),
      findsOneWidget,
    );
    await closeApp(tester, s);
  });
}
