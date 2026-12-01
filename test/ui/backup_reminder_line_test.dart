import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/ui/home/backup_reminder_line.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

const day = 86400000;

void main() {
  late AppServices s;
  var now = 0;

  /// The app with one expense created now (real time: created_at comes
  /// from the wall clock), then the test's clock moved [later] ahead.
  Future<void> start(WidgetTester tester, {int later = 0}) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    now = DateTime.now().millisecondsSinceEpoch;
    s = (await tester.runAsync(() async {
      final s = await testServices(nowMs: () => now);
      final cash = (await s.accounts.watchAll().first).single.id;
      await s.txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: 100,
        accountId: cash,
        name: 'Lunch',
        date: '2026-11-28',
      );
      return s;
    }))!;
    now += later;
    await tester.pumpWidget(testApp(s));
    await settle(tester);
  }

  /// A new Home, as after starting the app again.
  Future<void> reopen(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    await tester.pumpWidget(testApp(s));
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.runAsync(() => s.engine.stop());
    await settle(tester);
    await closeApp(tester, s);
  }

  final line = find.text('Back up your data');

  testWidgets('nothing is shown when no backup is due', (tester) async {
    await start(tester);
    expect(line, findsNothing);
    // A widget with no height counts as off stage to a finder.
    final widget = find.byType(BackupReminderLine, skipOffstage: false);
    expect(widget, findsOneWidget);
    expect(tester.getSize(widget).height, 0);
    await close(tester);
  });

  testWidgets('the line is shown when a backup is due', (tester) async {
    await start(tester, later: 15 * day);
    expect(line, findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Back up now'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Later'), findsOneWidget);
    await close(tester);
  });

  testWidgets('Later hides it and it stays hidden for 7 days', (tester) async {
    await start(tester, later: 15 * day);
    await tester.tap(find.widgetWithText(TextButton, 'Later'));
    await settle(tester);
    expect(line, findsNothing);
    now += 6 * day;
    await reopen(tester);
    expect(line, findsNothing);
    now += 2 * day;
    await reopen(tester);
    expect(line, findsOneWidget);
    await close(tester);
  });

  testWidgets('Back up now opens the export screen', (tester) async {
    await start(tester, later: 15 * day);
    await tester.tap(find.widgetWithText(TextButton, 'Back up now'));
    await settle(tester);
    expect(find.widgetWithText(AppBar, 'Backup and export'), findsOneWidget);
    await close(tester);
  });

  testWidgets('after a backup the line is gone', (tester) async {
    await start(tester, later: 15 * day);
    await tester.tap(find.widgetWithText(TextButton, 'Back up now'));
    await settle(tester);
    // What a saved backup does.
    await tester.runAsync(() => s.reminder.recordBackup());
    await tester.pageBack();
    await settle(tester);
    expect(line, findsNothing);
    await close(tester);
  });

  testWidgets('a backup made from Settings removes the line', (tester) async {
    await start(tester, later: 15 * day);
    expect(line, findsOneWidget);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await settle(tester);
    await tester.runAsync(() => s.reminder.recordBackup());
    await tester.tap(find.byIcon(Icons.home_outlined));
    await settle(tester);
    expect(line, findsNothing);
    await close(tester);
  });

  testWidgets('the line never covers or disables the + button', (
    tester,
  ) async {
    await start(tester, later: 15 * day);
    final add = find.byTooltip('Add');
    final lineRect = tester.getRect(find.byType(BackupReminderLine));
    expect(lineRect.overlaps(tester.getRect(add)), isFalse);
    await tester.tap(add);
    await settle(tester);
    expect(find.byKey(const Key('pad-5')), findsOneWidget);
    await close(tester);
  });
}
