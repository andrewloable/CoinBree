import 'package:coinbree/ui/app.dart';
import 'package:coinbree/ui/widgets/money_text.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<Text> shown(
    WidgetTester tester,
    MoneyTone tone, {
    bool dark = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: dark ? darkTheme : lightTheme,
        home: Scaffold(body: MoneyText(12345, 'USD', tone: tone)),
      ),
    );
    return tester.widget<Text>(find.byType(Text));
  }

  Color onSurface(WidgetTester tester) =>
      Theme.of(tester.element(find.byType(MoneyText))).colorScheme.onSurface;

  testWidgets('income has a plus and the income colour', (tester) async {
    final t = await shown(tester, MoneyTone.income);
    expect(t.data, r'+$123.45');
    expect(t.style!.color, const Color(0xFF1B6E3A));
  });

  testWidgets('income in dark uses the light green', (tester) async {
    final t = await shown(tester, MoneyTone.income, dark: true);
    expect(t.style!.color, const Color(0xFF8BD6A0));
  });

  testWidgets('spending has a minus and the text colour', (tester) async {
    final t = await shown(tester, MoneyTone.spending);
    expect(t.data, r'-$123.45');
    expect(t.style!.color, onSurface(tester));
  });

  testWidgets('plain has no sign', (tester) async {
    final t = await shown(tester, MoneyTone.plain);
    expect(t.data, r'$123.45');
  });

  testWidgets('every tone uses figures of equal width', (tester) async {
    for (final tone in MoneyTone.values) {
      final t = await shown(tester, tone);
      expect(
        t.style!.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
    }
  });

  testWidgets('zero has no sign', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: const Scaffold(body: MoneyText(0, 'USD', tone: MoneyTone.income)),
      ),
    );
    expect(find.text(r'$0.00'), findsOneWidget);
  });
}
