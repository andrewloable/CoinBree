import 'dart:convert';
import 'dart:io';

import 'package:coinbree/data/backup_file.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/ui/app_scope.dart';
import 'package:coinbree/ui/settings/export_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

/// The day testServices runs on (2026-11-28, 12:00 UTC), in local time.
String today() =>
    DateTime.utc(2026, 11, 28, 12).toLocal().toIso8601String().substring(0, 10);

void main() {
  late AppServices s;
  late List<(String, Uint8List, String)> saved;
  Object? answer;

  Future<bool> saver(
    BuildContext context,
    String name,
    Uint8List bytes,
    String mimeType,
  ) async {
    saved.add((name, bytes, mimeType));
    final a = answer;
    if (a is Exception) throw a;
    return a! as bool;
  }

  Future<void> open(WidgetTester tester, {SaveExport? save}) async {
    tester.view.physicalSize = const Size(600, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    saved = [];
    answer = true;
    s = (await tester.runAsync(() async {
      final s = await testServices();
      final cash = (await s.accounts.watchAll().first).single.id;
      await s.txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: 4200,
        accountId: cash,
        name: 'Lunch',
        date: '2026-11-28',
      );
      return s;
    }))!;
    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          services: s,
          child: ExportScreen(save: save ?? saver),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.widgetWithText(FilledButton, text));
    for (var i = 0; i < 10; i++) {
      await settle(tester, rounds: 2);
    }
  }

  Future<String?> lastBackup(WidgetTester tester) =>
      tester.runAsync<String?>(() => s.settings.get('last_backup_at'));

  const warning =
      'This file is not encrypted. Anyone who has it can read your records. '
      'Keep it somewhere safe.';

  testWidgets('Settings opens Backup and export', (tester) async {
    tester.view.physicalSize = const Size(600, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s = (await tester.runAsync(testServices))!;
    await tester.pumpWidget(testApp(s));
    await settle(tester);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await settle(tester);
    await tester.tap(find.text('Backup and export'));
    await settle(tester);
    expect(find.widgetWithText(AppBar, 'Backup and export'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('both warnings are shown', (tester) async {
    await open(tester);
    expect(find.text(warning), findsNWidgets(2));
    expect(find.text('No backup made yet.'), findsOneWidget);
    expect(
      find.text('For spreadsheets. It cannot be restored into CoinBree.'),
      findsOneWidget,
    );
    await closeApp(tester, s);
  });

  testWidgets('Save backup file hands over a backup named for today', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'Save backup file');
    expect(saved.single.$1, 'coinbree-backup-${today()}.json');
    expect(saved.single.$3, 'application/json');
    final content = decodeBackup(saved.single.$2);
    expect(
      content.ops.where((o) => o.table == 'txn').single.row['name'],
      'Lunch',
    );
    expect(content.ops.where((o) => o.table == 'account'), hasLength(1));
    await closeApp(tester, s);
  });

  testWidgets('a saved backup records the time and shows it', (tester) async {
    await open(tester);
    await tap(tester, 'Save backup file');
    expect(await lastBackup(tester), '${s.nowMs()}');
    expect(find.text('Backup saved.'), findsOneWidget);
    expect(find.textContaining('Last backup:'), findsOneWidget);
    expect(find.text('No backup made yet.'), findsNothing);
    await closeApp(tester, s);
  });

  testWidgets('a cancelled save records nothing', (tester) async {
    await open(tester);
    answer = false;
    await tap(tester, 'Save backup file');
    expect(saved, hasLength(1));
    expect(await lastBackup(tester), isNull);
    expect(find.text('Backup saved.'), findsNothing);
    expect(find.text('No backup made yet.'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('Save CSV file hands over the CSV named for today', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'Save CSV file');
    expect(saved.single.$1, 'coinbree-transactions-${today()}.csv');
    expect(saved.single.$3, 'text/csv');
    expect(utf8.decode(saved.single.$2.sublist(3)), contains('Lunch'));
    expect(find.text('CSV saved.'), findsOneWidget);
    expect(await lastBackup(tester), isNull, reason: 'a CSV is not a backup');
    await closeApp(tester, s);
  });

  testWidgets('a failed save says so and records nothing', (tester) async {
    await open(tester);
    answer = const FileSystemException('disk full');
    await tap(tester, 'Save backup file');
    expect(find.text('The file could not be saved.'), findsOneWidget);
    expect(await lastBackup(tester), isNull);
    await closeApp(tester, s);
  });

  testWidgets('no temporary file is left after sharing on a phone', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    late String sharedPath;
    var existedWhileSharing = false;
    await open(
      tester,
      save: phoneSaver(
        share: (path, mimeType, origin) async {
          sharedPath = path;
          existedWhileSharing = File(path).existsSync();
          return true;
        },
      ),
    );
    await tap(tester, 'Save backup file');
    expect(existedWhileSharing, isTrue);
    expect(sharedPath, startsWith('${s.folder}/export/'));
    expect(File(sharedPath).existsSync(), isFalse);
    final dir = Directory('${s.folder}/export');
    expect(!dir.existsSync() || dir.listSync().isEmpty, isTrue);
    expect(find.text('Backup saved.'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
    await closeApp(tester, s);
  });

  testWidgets('backup warnings are not errors', (tester) async {
    await open(tester);
    final error = Theme.of(tester.element(find.text(warning).first))
        .colorScheme
        .error;
    for (final t in tester.widgetList<Text>(find.text(warning))) {
      expect(t.style?.color, isNot(error));
    }
    expect(find.byIcon(Icons.info_outline), findsNWidgets(2));
    await closeApp(tester, s);
  });
}
