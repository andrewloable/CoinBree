// The Phase 2 device check, driven on a real phone with the owner's own
// PocketMoney library, copied by a script into the app's Documents folder as
// library.pmdb. It prints counts and timings only: never a name, an amount
// or a date from the library.
import 'dart:io';

import 'package:coinbree/main.dart' as app;
import 'package:coinbree/security/device_auth.dart';
import 'package:coinbree/ui/entry/entry_sheet.dart';
import 'package:coinbree/ui/settings/import_screen.dart';
import 'package:coinbree/ui/shell/app_shell.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'lock_setup.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Phase 2 on this phone', (tester) async {
    void report(String s) => debugPrint('PHASE2 $s');

    // The script copies the library once the app is installed.
    final docs = await getApplicationDocumentsDirectory();
    final library = File('${docs.path}/library.pmdb');
    for (var i = 0; i < 120 && !library.existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    expect(library.existsSync(), isTrue, reason: 'library.pmdb was copied');

    await app.runCoinBree(auth: NoDeviceAuth());
    await passLockSetup(tester);
    const fresh = 'No, this is my first';
    for (var i = 0; i < 40 && find.text(fresh).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    await tester.pumpAndSettle();
    // First run asks whether another device is in use: this one is the first.
    if (find.text(fresh).evaluate().isNotEmpty) {
      await tester.tap(find.text(fresh));
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder f) async {
      if (FocusManager.instance.primaryFocus?.context?.widget is EditableText) {
        FocusManager.instance.primaryFocus!.unfocus();
        await tester.pumpAndSettle(const Duration(milliseconds: 600));
      }
      await tester.ensureVisible(f);
      await tester.tap(f);
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
    }

    Future<Duration> until(Finder f, {int seconds = 600}) async {
      final w = Stopwatch()..start();
      while (f.evaluate().isEmpty && w.elapsed.inSeconds < seconds) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(f, findsWidgets);
      return w.elapsed;
    }

    // First run, as a new device would.
    await tester.enterText(find.widgetWithText(TextField, 'Currency'), 'PHP');
    await tester.pumpAndSettle();
    await tap(find.text('Start'));

    Future<void> openImport() async {
      Navigator.of(tester.element(find.byType(AppShell))).push(
        MaterialPageRoute<void>(
          builder: (_) => ImportScreen(choose: () async => XFile(library.path)),
        ),
      );
      await tester.pumpAndSettle();
    }

    // Import, timing the preview and the run.
    await openImport();
    await tester.tap(find.text('Choose file'));
    final preview = await until(find.textContaining('This will add or update'));
    report('preview ${preview.inMilliseconds} ms');
    final summary = [
      for (final e in find.byType(Text).evaluate())
        (e.widget as Text).data ?? '',
    ];
    for (final line in summary) {
      // Counts only: these lines hold numbers, never names.
      if (line.startsWith('Accounts:') ||
          line.startsWith('Categories:') ||
          line.startsWith('Transactions:') ||
          line.startsWith('This will') ||
          line.contains('already up to date') ||
          line.contains(': ') && RegExp(r': \d+$').hasMatch(line)) {
        report('summary: $line');
      }
    }
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Import'));
    await tester.tap(find.widgetWithText(FilledButton, 'Import'));
    final run = await until(find.textContaining('Imported.'));
    report('import ${run.inMilliseconds} ms');
    await tap(find.text('Done'));

    // Scrolling Transactions, top to bottom and back.
    await tap(find.byIcon(Icons.receipt_long_outlined));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    final list = find.byType(Scrollable).hitTestable().last;
    final frames = <FrameTiming>[];
    void collect(List<FrameTiming> t) => frames.addAll(t);
    SchedulerBinding.instance.addTimingsCallback(collect);
    for (var i = 0; i < 8; i++) {
      await tester.fling(list, const Offset(0, -2500), 6000);
      await tester.pumpAndSettle();
    }
    for (var i = 0; i < 8; i++) {
      await tester.fling(list, const Offset(0, 2500), 6000);
      await tester.pumpAndSettle();
    }
    await Future<void>.delayed(const Duration(seconds: 1));
    SchedulerBinding.instance.removeTimingsCallback(collect);
    double ms(Duration d) => d.inMicroseconds / 1000;
    final build = [for (final f in frames) ms(f.buildDuration)]..sort();
    final raster = [for (final f in frames) ms(f.rasterDuration)]..sort();
    String stat(List<double> v) => v.isEmpty
        ? 'none'
        : 'median ${v[v.length ~/ 2].toStringAsFixed(1)} ms, '
              '90th ${v[(v.length * 9) ~/ 10].toStringAsFixed(1)} ms, '
              'worst ${v.last.toStringAsFixed(1)} ms';
    report(
      'scrolling: ${frames.length} frames; build ${stat(build)}; '
      'raster ${stat(raster)}; '
      'over 16.7 ms: ${frames.where((f) => ms(f.totalSpan) > 16.7).length}',
    );

    // Three often used names: the top three chips of a new entry.
    await tap(find.byTooltip('Add'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    final chips = [
      for (final e
          in find
              .descendant(
                of: find.byType(EntrySheet),
                matching: find.byType(ActionChip),
              )
              .evaluate())
        ((e.widget as ActionChip).label as Text).data!,
    ];
    report('entry sheet shows ${chips.length} name chips');
    expect(chips, isNotEmpty);
    Navigator.of(tester.element(find.byType(AppShell))).pop();
    await tester.pumpAndSettle();
    for (final (i, name) in chips.take(3).indexed) {
      final w = Stopwatch()..start();
      await tester.enterText(
        find.widgetWithText(TextField, 'Search by name'),
        name,
      );
      await tester.pump(const Duration(milliseconds: 300));
      await until(find.widgetWithText(ListTile, name));
      report('search ${i + 1}: results after ${w.elapsedMilliseconds} ms');
    }

    // The same file again.
    await tap(find.byIcon(Icons.home_outlined));
    await openImport();
    await tester.tap(find.text('Choose file'));
    await until(find.textContaining('This will add or update'));
    final again = find.widgetWithText(FilledButton, 'Nothing to import');
    report(
      'second import offers nothing to import: ${again.evaluate().isNotEmpty}',
    );
    expect(again, findsOneWidget);
    library.deleteSync();
  });
}
