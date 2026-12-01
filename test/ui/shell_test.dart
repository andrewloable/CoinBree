import 'package:coinbree/data/settings_store.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/ui/start_failure_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  late AppServices s;

  Future<void> open(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s = (await tester.runAsync(testServices))!;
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
    expect(scaleOf(find.text('Total')), 1.6, reason: 'Home still scales');
    await close(tester);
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
