import 'dart:convert';

import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/backup_file.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/ui/app_scope.dart';
import 'package:coinbree/ui/first_run/first_run_screen.dart';
import 'package:coinbree/ui/settings/restore_screen.dart';
import 'package:coinbree/ui/shell/app_shell.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  late AppServices s;
  late Uint8List file;

  /// A backup from another install: a Bank account, a Rent category and two
  /// transactions, or with [accounts] false only the category.
  Future<Uint8List> backupFromElsewhere({bool accounts = true}) async {
    final other = await testServices(firstRun: true);
    final cat = await other.categories.create(name: 'Rent');
    if (accounts) {
      final bank = await other.accounts.create(
        name: 'Bank',
        type: AccountType.bank,
        currency: 'PHP',
      );
      for (final n in ['Lunch', 'Rent payment']) {
        await other.txns.addEntry(
          kind: TxnKind.expense,
          amountMinor: 100,
          accountId: bank,
          name: n,
          categoryId: cat,
          date: '2026-11-28',
        );
      }
    }
    final bytes = await buildBackup(other.store, now: DateTime(2026, 11, 30));
    await closeTestServices(other);
    return bytes;
  }

  Future<void> setUpServices(
    WidgetTester tester, {
    bool firstRun = false,
    bool accounts = true,
  }) async {
    tester.view.physicalSize = const Size(600, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      file = await backupFromElsewhere(accounts: accounts);
      s = await testServices(firstRun: firstRun);
    });
  }

  Future<XFile?> choose() async => XFile.fromData(file, name: 'backup.json');

  Future<void> openScreen(WidgetTester tester) async {
    await setUpServices(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          services: s,
          child: RestoreScreen(choose: choose),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.tap(f);
    for (var i = 0; i < 8; i++) {
      await settle(tester, rounds: 2);
    }
  }

  Future<List<String>> accountNames(WidgetTester tester) async => [
    for (final a in (await tester.runAsync(() => s.accounts.watchAll().first))!)
      a.name,
  ];

  Future<void> close(WidgetTester tester) async {
    await tester.runAsync(() => s.engine.stop());
    await settle(tester);
    await closeApp(tester, s);
  }

  testWidgets('the preview shows the counts and writes nothing', (
    tester,
  ) async {
    await openScreen(tester);
    await tap(tester, find.text('Choose file'));
    expect(find.text('Backup from Nov 30, 2026'), findsOneWidget);
    expect(find.text('Accounts: 1'), findsOneWidget);
    expect(find.text('Categories: 1'), findsOneWidget);
    expect(find.text('Transactions: 2'), findsOneWidget);
    expect(find.text('This will add or update 4 rows.'), findsOneWidget);
    expect(find.text('0 rows are already up to date.'), findsOneWidget);
    expect(
      find.text('Restoring never replaces anything newer than the backup.'),
      findsOneWidget,
    );
    expect(find.textContaining('could not be read'), findsNothing);
    expect(await accountNames(tester), ['Cash']);
    await close(tester);
  });

  testWidgets('Restore adds the rows and reports the count', (tester) async {
    await openScreen(tester);
    await tap(tester, find.text('Choose file'));
    await tap(tester, find.widgetWithText(FilledButton, 'Restore'));
    expect(find.text('Restored. 4 rows added or updated.'), findsOneWidget);
    expect((await accountNames(tester))..sort(), ['Bank', 'Cash']);
    await close(tester);
  });

  testWidgets('restoring the same file again says everything is here', (
    tester,
  ) async {
    await openScreen(tester);
    await tap(tester, find.text('Choose file'));
    await tap(tester, find.widgetWithText(FilledButton, 'Restore'));
    // A fresh screen for the second try.
    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          services: s,
          child: RestoreScreen(key: UniqueKey(), choose: choose),
        ),
      ),
    );
    await settle(tester);
    await tap(tester, find.text('Choose file'));
    expect(
      find.text('Everything in this backup is already here.'),
      findsOneWidget,
    );
    expect(find.widgetWithText(FilledButton, 'Restore'), findsNothing);
    // Nothing to do: the way out says so.
    expect(find.text('Cancel'), findsNothing);
    expect(find.text('Done'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a file that is not a backup says so', (tester) async {
    await openScreen(tester);
    file = Uint8List.fromList(utf8.encode('{"hello": 1}'));
    await tap(tester, find.text('Choose file'));
    expect(find.text('That file is not a CoinBree backup.'), findsOneWidget);
    file = Uint8List.fromList(utf8.encode('{"coinbree_backup": 3, "ops": []}'));
    await tap(tester, find.text('Choose file'));
    expect(
      find.text(
        'That backup was made by a newer CoinBree. Update the app, then try '
        'again.',
      ),
      findsOneWidget,
    );
    await close(tester);
  });

  testWidgets('Cancel changes nothing', (tester) async {
    await openScreen(tester);
    await tap(tester, find.text('Choose file'));
    await tap(tester, find.text('Cancel'));
    expect(await accountNames(tester), ['Cash']);
    await close(tester);
  });

  testWidgets('unreadable rows are mentioned', (tester) async {
    await openScreen(tester);
    final json = jsonDecode(utf8.decode(file)) as Map<String, Object?>;
    (json['ops']! as List<Object?>).add({'table': 'txn', 'id': 'x'});
    file = Uint8List.fromList(utf8.encode(jsonEncode(json)));
    await tap(tester, find.text('Choose file'));
    expect(
      find.text('1 rows could not be read and will be left out.'),
      findsOneWidget,
    );
    await close(tester);
  });

  testWidgets('Backup and export opens the restore', (tester) async {
    await setUpServices(tester);
    tester.view.physicalSize = const Size(600, 2000);
    await tester.pumpWidget(testApp(s));
    await settle(tester);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await settle(tester);
    await tap(tester, find.text('Backup and export'));
    await tap(tester, find.text('Restore from a backup file'));
    expect(
      find.widgetWithText(AppBar, 'Restore from a backup file'),
      findsOneWidget,
    );
    await close(tester);
  });

  group('at first run', () {
    Future<void> firstRun(WidgetTester tester, {bool accounts = true}) async {
      await setUpServices(tester, firstRun: true, accounts: accounts);
      await tester.pumpWidget(
        testApp(s, firstRun: FirstRunScreen(chooseRestore: choose)),
      );
      await settle(tester);
    }

    testWidgets('first run offers Restore from a backup file', (tester) async {
      await firstRun(tester);
      expect(find.text('Restore from a backup file'), findsOneWidget);
      await close(tester);
    });

    testWidgets('a restore at first run shows the shell with the restored '
        'accounts and no starter list', (tester) async {
      await firstRun(tester);
      await tap(tester, find.text('Restore from a backup file'));
      await tap(tester, find.text('Choose file'));
      await tap(tester, find.widgetWithText(FilledButton, 'Restore'));
      await tap(tester, find.widgetWithText(FilledButton, 'Done'));
      expect(find.byType(AppShell), findsOneWidget);
      expect(await accountNames(tester), ['Bank']);
      final cats = (await tester.runAsync(
        () => s.categories.watchAll().first,
      ))!;
      expect([for (final c in cats) c.name], ['Rent']);
      await close(tester);
    });

    testWidgets('a backup with no accounts returns to the question', (
      tester,
    ) async {
      await firstRun(tester, accounts: false);
      await tap(tester, find.text('Restore from a backup file'));
      await tap(tester, find.text('Choose file'));
      await tap(tester, find.widgetWithText(FilledButton, 'Restore'));
      await tap(tester, find.widgetWithText(FilledButton, 'Done'));
      expect(find.text('That backup has no accounts.'), findsOneWidget);
      expect(
        find.text('Do you already use CoinBree on another device?'),
        findsOneWidget,
      );
      await close(tester);
    });
  });

  testWidgets('restore explains itself before a file is chosen', (
    tester,
  ) async {
    await openScreen(tester);
    expect(
      find.textContaining('never replaces anything newer'),
      findsOneWidget,
    );
    expect(
      find.text('You will see what changes before anything is restored.'),
      findsOneWidget,
    );
    await closeApp(tester, s);
  });
}
