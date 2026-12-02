import 'dart:io';

import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/sync/op.dart';
import 'package:coinbree/sync/qr_payload.dart';
import 'package:coinbree/sync/sync_key.dart';
import 'package:coinbree/ui/first_run/first_run_screen.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pmdb_fixture.dart';
import '../support/rpc_p2p_port.dart';
import '../support/standard_pmdb.dart';
import '../support/test_app.dart';

void main() {
  late AppServices s;

  var factoryCalls = 0;

  /// [answer] taps "No, this is my first" so the form is shown.
  Future<void> open(
    WidgetTester tester, {
    bool withAccount = false,
    bool answer = true,
    FirstRunScreen? firstRun,
  }) async {
    factoryCalls = 0;
    s = (await tester.runAsync(
      () => testServices(
        firstRun: true,
        portFactory: () async {
          factoryCalls++;
          return RpcP2pPort(FakeBareWorklet(hub: FakeSwarmHub()));
        },
      ),
    ))!;
    if (withAccount) {
      await tester.runAsync(
        () => s.accounts.create(
          name: 'Cash',
          type: AccountType.cash,
          currency: 'PHP',
        ),
      );
    }
    await tester.pumpWidget(testApp(s, firstRun: firstRun));
    await tester.pumpAndSettle();
    if (answer && !withAccount) {
      await tester.tap(find.text('No, this is my first'));
      await tester.pumpAndSettle();
    }
  }

  Finder field(String label) => find.widgetWithText(TextField, label);
  bool startEnabled(WidgetTester tester) =>
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Start'))
          .onPressed !=
      null;

  testWidgets('a device with no accounts shows first run', (tester) async {
    await open(tester);
    expect(find.text('Start'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(NavigationRail), findsNothing);
    await closeApp(tester, s);
  });

  testWidgets('Start is disabled for a bad currency', (tester) async {
    await open(tester);
    for (final c in ['PH', 'P1P', '']) {
      await tester.enterText(field('Currency'), c);
      await tester.pump();
      expect(startEnabled(tester), isFalse, reason: c);
    }
    await tester.enterText(field('Currency'), 'PHP');
    await tester.pump();
    expect(startEnabled(tester), isTrue);
    await closeApp(tester, s);
  });

  testWidgets('Start is disabled for an empty account name', (tester) async {
    await open(tester);
    await tester.enterText(field('First account'), '   ');
    await tester.pump();
    expect(startEnabled(tester), isFalse);
    await closeApp(tester, s);
  });

  testWidgets('the currency is upper-cased as typed', (tester) async {
    await open(tester);
    await tester.enterText(field('Currency'), 'php');
    await tester.pump();
    expect(find.text('PHP'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets(
    'Start creates the account and the starter categories and shows Home',
    (tester) async {
      await open(tester);
      await tester.enterText(field('Currency'), 'php');
      await tester.enterText(field('First account'), 'Wallet');
      await tester.tap(find.byType(DropdownButton<AccountType>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bank').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      final accounts = (await tester.runAsync(
        () => s.accounts.watchAll().first,
      ))!;
      expect(accounts.map((a) => (a.name, a.type, a.currency)), [
        ('Wallet', AccountType.bank, 'PHP'),
      ]);
      final cats = (await tester.runAsync(
        () => s.categories.watchAll().first,
      ))!;
      expect(cats, hasLength(10));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Home'), findsOneWidget);
      await closeApp(tester, s);
    },
  );

  testWidgets('a device that already has an account skips first run', (
    tester,
  ) async {
    await open(tester, withAccount: true);
    expect(find.text('Start'), findsNothing);
    expect(find.widgetWithText(AppBar, 'Home'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('a new device is asked the question with three choices', (
    tester,
  ) async {
    await open(tester, answer: false);
    expect(
      find.text('Do you already use CoinBree on another device?'),
      findsOneWidget,
    );
    for (final b in [
      'Yes, link this device',
      'No, this is my first',
      'Import from PocketMoney',
    ]) {
      expect(find.text(b), findsOneWidget);
    }
    expect(find.text('Start'), findsNothing);
    await closeApp(tester, s);
  });

  testWidgets('No starts no runtime, and its back arrow returns', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Yes, link this device'), findsOneWidget);
    await tester.tap(find.text('No, this is my first'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Currency'), 'PHP');
    await tester.tap(find.text('Start'));
    await settle(tester);
    expect(find.widgetWithText(AppBar, 'Home'), findsOneWidget);
    expect(factoryCalls, 0);
    expect(await tester.runAsync(() => s.syncKeys.read()), isNull);
    await closeApp(tester, s);
  });

  Op accountOp(String id) => Op(
    table: 'account',
    id: id,
    hlc: 5,
    by: 'f' * 64,
    row: {
      'name': 'Their wallet',
      'type': 'cash',
      'currency': 'PHP',
      'opening_balance_minor': 0,
      'in_total': 1,
      'archived': 0,
      'note': '',
      'sort': 0,
    },
  );

  Op categoryOp(String id, String name) => Op(
    table: 'category',
    id: id,
    hlc: 5,
    by: 'f' * 64,
    row: {'name': name, 'colour': '#0E9C9A', 'archived': 0, 'sort': 0},
  );

  testWidgets('Yes links, waits for the data, and adds no starter list', (
    tester,
  ) async {
    final key = SyncKey.generate();
    await open(
      tester,
      answer: false,
      firstRun: FirstRunScreen(scan: (_) async => KeyPayload(key)),
    );
    await tester.tap(find.text('Yes, link this device'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Type the key'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), key.text);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Link'));
    await settle(tester);
    expect(find.text('Receiving your data'), findsOneWidget);
    expect(
      find.text('Keep CoinBree open on your other device.'),
      findsOneWidget,
    );
    // The other device's rows arrive as remote operations (the sync itself
    // is covered by the engine tests).
    await tester.runAsync(
      () => s.store.applyOps([
        categoryOp('c1', 'Rent'),
        categoryOp('c2', 'Fun'),
        accountOp('a1'),
      ]),
    );
    await settle(tester);
    expect(find.widgetWithText(AppBar, 'Home'), findsOneWidget);
    expect(find.text('Their wallet'), findsWidgets);
    final cats = (await tester.runAsync(() => s.categories.watchAll().first))!;
    expect(cats.map((c) => c.name).toSet(), {'Rent', 'Fun'});
    await closeApp(tester, s);
  });

  testWidgets('Back from the waiting view returns to the question', (
    tester,
  ) async {
    final key = SyncKey.generate();
    await open(tester, answer: false);
    await tester.tap(find.text('Yes, link this device'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Type the key'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), key.text);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Link'));
    await settle(tester);
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Yes, link this device'), findsOneWidget);
    expect(await tester.runAsync(() => s.syncKeys.read()), key);
    await closeApp(tester, s);
  });

  Future<String> library(void Function(PmdbFixture f)? build) async {
    final dir = Directory.systemTemp.createTempSync('coinbree-first-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/library.pmdb';
    if (build == null) {
      Std(path);
    } else {
      final f = PmdbFixture(path);
      build(f);
      f.close();
    }
    return path;
  }

  Future<void> importFrom(WidgetTester tester, String path) async {
    await open(
      tester,
      answer: false,
      firstRun: FirstRunScreen(chooseImport: () async => XFile(path)),
    );
    await tester.tap(find.text('Import from PocketMoney'));
    await settle(tester);
    await tester.tap(find.text('Choose file'));
    await settle(tester, rounds: 10);
  }

  testWidgets('an import with accounts shows the shell and no starter list', (
    tester,
  ) async {
    final path = (await tester.runAsync(() => library(null)))!;
    await importFrom(tester, path);
    await tester.tap(find.widgetWithText(FilledButton, 'Import'));
    await settle(tester, rounds: 10);
    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(find.widgetWithText(AppBar, 'Home'), findsOneWidget);
    final cats = (await tester.runAsync(() => s.categories.watchAll().first))!;
    expect(cats.where((c) => c.id.startsWith('starter-')), isEmpty);
    expect(cats, isNotEmpty);
    await closeApp(tester, s);
  });

  testWidgets('an import with no accounts returns to the question', (
    tester,
  ) async {
    final path = (await tester.runAsync(
      () => library((f) {
        f.addCurrency(id: 'c', code: 'PHP');
        f.addCategory(id: 'food', name: 'Food');
      }),
    ))!;
    await importFrom(tester, path);
    await tester.tap(find.widgetWithText(FilledButton, 'Import'));
    await settle(tester, rounds: 10);
    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(
      find.text(
        'That library has no accounts. Choose "No, this is my first" to add '
        'one.',
      ),
      findsOneWidget,
    );
    await closeApp(tester, s);
  });

  testWidgets('each choice is explained', (tester) async {
    await open(tester, answer: false);
    for (final line in [
      'Copy your records from a phone or computer that has CoinBree.',
      'Start with an empty book and one account.',
      'Bring in your PocketMoney history.',
      'Use a CoinBree backup file you saved.',
    ]) {
      expect(find.text(line), findsOneWidget, reason: line);
    }
    await closeApp(tester, s);
  });

  testWidgets('the form has a header with back', (tester) async {
    await open(tester);
    final header = find.ancestor(
      of: find.text('Set up your first account'),
      matching: find.byType(Row),
    );
    expect(
      find.descendant(of: header, matching: find.byType(BackButton)),
      findsOneWidget,
    );
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Yes, link this device'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('the account type is labelled', (tester) async {
    await open(tester);
    expect(find.text('Account type'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('no counter on the currency', (tester) async {
    await open(tester);
    await tester.enterText(field('Currency'), 'PHP');
    await tester.pumpAndSettle();
    expect(find.text('0/3'), findsNothing);
    expect(find.text('3/3'), findsNothing);
    await closeApp(tester, s);
  });
}
