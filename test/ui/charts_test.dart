import 'package:coinbree/ui/insights/bar_chart.dart';
import 'package:coinbree/ui/insights/donut_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> show(WidgetTester tester, Widget chart) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: SizedBox(width: 360, child: chart)),
      ),
    ),
  );

  const donut = DonutChart(
    values: [30, 10],
    colours: [Color(0xFF00AA00), Color(0xFFAA0000)],
    centre: r'$40.00',
    label: 'Spending by category: Food 75%, Transport 25%',
  );

  BarChart bars(List<String> months) => BarChart(
    income: [for (final _ in months) 500],
    spending: [for (final _ in months) 300],
    months: months,
    topLabel: (v) => '\$$v',
    label: 'Income and spending by month',
  );

  T painter<T>(WidgetTester tester) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((c) => c.painter)
      .whereType<T>()
      .single;

  /// What [measure] gives on the chart at text size 1.0, then at 2.0.
  Future<(T, T)> atBothSizes<T, P>(
    WidgetTester tester,
    Widget chart,
    T Function(P painter) measure,
  ) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await show(tester, chart);
    final normal = measure(painter<P>(tester));
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    await show(tester, chart);
    return (normal, measure(painter<P>(tester)));
  }

  testWidgets('donut text follows text size', (tester) async {
    final (normal, large) = await atBothSizes<double, DonutPainter>(
      tester,
      donut,
      (p) => p.centreText(1000).height,
    );
    expect(large, greaterThanOrEqualTo(normal * 1.8));
  });

  testWidgets('a long total shrinks to fit the hole, but not below 0.6', (
    tester,
  ) async {
    await show(tester, donut);
    final p = painter<DonutPainter>(tester);
    final short = p.centreText(1000);
    final squeezed = p.centreText(10);
    expect(squeezed.width, lessThan(short.width));
    expect(squeezed.width, greaterThan(short.width * 0.55));
  });

  testWidgets('bar labels follow text size', (tester) async {
    // A slot just wide enough for the short names at the normal size.
    await show(tester, bars(['Oct', 'Nov', 'Dec']));
    final p = painter<BarPainter>(tester);
    var slot = 1.0;
    while (p.monthLabels(slot).first != 'Oct') {
      slot += 1;
    }
    final (normal, large) = await atBothSizes<List<String>, BarPainter>(
      tester,
      bars(['Oct', 'Nov', 'Dec']),
      (p) => p.monthLabels(slot),
    );
    expect(normal, ['Oct', 'Nov', 'Dec']);
    expect(large, ['O', 'N', 'D']);
  });

  testWidgets('months show short names when they fit, letters when not', (
    tester,
  ) async {
    await show(tester, bars(['Oct', 'Nov', 'Dec']));
    final p = painter<BarPainter>(tester);
    expect(p.monthLabels(120), ['Oct', 'Nov', 'Dec']);
    expect(p.monthLabels(8), ['O', 'N', 'D']);
  });

  testWidgets('bar chart has a legend', (tester) async {
    await show(tester, bars(['Oct', 'Nov', 'Dec']));
    final chart = tester.getRect(find.byType(CustomPaint).last);
    for (final key in ['Income', 'Spending']) {
      expect(tester.getRect(find.text(key)).top, greaterThan(chart.top));
    }
  });

  testWidgets('charts describe themselves', (tester) async {
    final handle = tester.ensureSemantics();
    await show(tester, donut);
    expect(find.bySemanticsLabel(RegExp('Food')), findsOneWidget);
    handle.dispose();
  });
}
