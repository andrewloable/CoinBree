import 'package:coinbree/data/settings_store.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/ui/entry/pickers.dart';
import 'package:coinbree/ui/start_failure_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  late AppServices s;

  Future<void> open(WidgetTester tester, Size size, {int rows = 0}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s = (await tester.runAsync(testServices))!;
    await tester.runAsync(() async {
      final cash = (await s.accounts.watchAll().first).single.id;
      for (var i = 0; i < rows; i++) {
        await s.txns.addEntry(
          kind: TxnKind.expense,
          amountMinor: 100,
          accountId: cash,
          name: 'row $i',
          date: todayIso(),
        );
      }
    });
    await tester.pumpWidget(testApp(s));
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) => closeApp(tester, s);

  testWidgets('a narrow window has a bottom bar', (tester) async {
    await open(tester, const Size(400, 800));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    await close(tester);
  });

  testWidgets('bottom bar labels keep their size with large text', (
    tester,
  ) async {
    // An iPhone with a larger text size: "Transactions" wrapped onto two
    // lines and pushed its item out of line with the others. The bar's
    // labels keep their normal size; the rest of the screen still scales.
    // (The test font draws every letter as a square, so line counts here
    // would not match a phone; the scaling is what the fix controls.)
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, const Size(390, 844));
    double scaleOf(Finder f) =>
        MediaQuery.textScalerOf(tester.element(f)).scale(10) / 10;
    for (final t in ['Home', 'Transactions', 'Insights', 'Settings']) {
      final label = find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(t),
      );
      expect(scaleOf(label), 1.0, reason: t);
    }
    expect(scaleOf(find.text('Latest')), 1.6, reason: 'Home still scales');
    await close(tester);
  });

  group('the + button', () {
    Future<void> go(WidgetTester tester, String label) async {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      await settle(tester);
    }

    double scale(WidgetTester tester) => tester
        .widget<AnimatedScale>(
          find.ancestor(
            of: find.byType(FloatingActionButton),
            matching: find.byType(AnimatedScale),
          ),
        )
        .scale;

    testWidgets('add button only on Home and Transactions', (tester) async {
      await open(tester, const Size(400, 800));
      await settle(tester);
      for (final (tab, shown) in [
        ('Home', true),
        ('Transactions', true),
        ('Insights', false),
        ('Settings', false),
      ]) {
        await go(tester, tab);
        expect(
          find.byTooltip('Add'),
          shown ? findsOneWidget : findsNothing,
          reason: tab,
        );
      }
      await close(tester);
    });

    testWidgets('the rail layout follows the same rule', (tester) async {
      await open(tester, const Size(1000, 800));
      await settle(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Settings'),
        ),
      );
      await settle(tester);
      expect(find.byTooltip('Add'), findsNothing);
      await close(tester);
    });

    testWidgets('add button hides while scrolling down', (tester) async {
      await open(tester, const Size(400, 800), rows: 12);
      await settle(tester);
      expect(scale(tester), 1);
      await tester.drag(find.byType(ListView).first, const Offset(0, -300));
      await settle(tester);
      expect(scale(tester), 0);
      await tester.drag(find.byType(ListView).first, const Offset(0, 300));
      await settle(tester);
      expect(scale(tester), 1);
      await close(tester);
    });

    testWidgets('it comes back after a tab change', (tester) async {
      await open(tester, const Size(400, 800), rows: 12);
      await settle(tester);
      await tester.drag(find.byType(ListView).first, const Offset(0, -300));
      await settle(tester);
      await go(tester, 'Transactions');
      expect(scale(tester), 1);
      await close(tester);
    });

    testWidgets('the shortcut opens the entry sheet on Settings', (
      tester,
    ) async {
      await open(tester, const Size(400, 800));
      await settle(tester);
      await go(tester, 'Settings');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settle(tester);
      expect(find.widgetWithText(FilledButton, 'Save'), findsOneWidget);
      await close(tester);
    });
  });

  testWidgets('a wide window has a side rail', (tester) async {
    await open(tester, const Size(1000, 800));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    await close(tester);
  });

  testWidgets('the shell has four destinations, in order', (tester) async {
    await open(tester, const Size(400, 800));
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(
      [for (final d in bar.destinations) (d as NavigationDestination).label],
      ['Home', 'Transactions', 'Insights', 'Settings'],
    );
    await tester.tap(find.text('Insights'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Insights'), findsOneWidget);
    await close(tester);
  });

  testWidgets('tapping a destination shows its screen', (tester) async {
    await open(tester, const Size(400, 800));
    await tester.tap(find.text('Transactions'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Transactions'), findsOneWidget);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Settings'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the destination survives a resize', (tester) async {
    await open(tester, const Size(400, 800));
    await tester.tap(find.text('Transactions'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(1000, 800);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.widgetWithText(AppBar, 'Transactions'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the theme follows the setting', (tester) async {
    await open(tester, const Size(400, 800));
    ThemeMode mode() =>
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode!;
    expect(mode(), ThemeMode.system);
    for (final (t, m) in [
      (AppTheme.dark, ThemeMode.dark),
      (AppTheme.light, ThemeMode.light),
      (AppTheme.system, ThemeMode.system),
    ]) {
      await tester.runAsync(() => s.settings.setTheme(t));
      await tester.pumpAndSettle();
      expect(mode(), m);
    }
    await close(tester);
  });

  for (final (p, text) in [
    (StartProblem.notEncrypted, 'without encryption'),
    (StartProblem.keyMissing, 'key is gone'),
    (StartProblem.keyWrong, 'could not be opened'),
  ]) {
    testWidgets('start problem ${p.name} has its message and no button', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(home: StartFailureScreen(problem: p)),
      );
      expect(find.textContaining(text), findsOneWidget);
      expect(find.text('CoinBree'), findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w is ButtonStyleButton),
        findsNothing,
      );
    });
  }
}
