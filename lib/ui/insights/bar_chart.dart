import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../data/chart_math.dart';

/// Two bars per month: income in the primary colour, spending in the error
/// colour, with a legend under them. Months are labelled by their short
/// names ([months], such as "Sep") where those fit, else by their first
/// letter. [label] states the figures in words.
class BarChart extends StatelessWidget {
  const BarChart({
    super.key,
    required this.income,
    required this.spending,
    required this.months,
    required this.topLabel,
    required this.label,
  });

  final List<int> income;
  final List<int> spending;
  final List<String> months;
  final String Function(int) topLabel;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final top = niceCeiling(
      [...income, ...spending].fold(0, (a, b) => a > b ? a : b),
    );
    final incomeColour = theme.colorScheme.primary;
    final spendingColour = theme.colorScheme.error;
    Widget key(Color colour, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 12, height: 12, color: colour),
        const SizedBox(width: 6),
        Text(text),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          // Its own node: the legend below is read on its own.
          container: true,
          label: label,
          excludeSemantics: true,
          child: SizedBox(
            height: 220,
            child: CustomPaint(
              size: Size.infinite,
              painter: BarPainter(
                income: income,
                spending: spending,
                months: months,
                top: top,
                topText: topLabel(top),
                halfText: topLabel(top ~/ 2),
                incomeColour: incomeColour,
                spendingColour: spendingColour,
                gridColour: theme.colorScheme.outlineVariant,
                textStyle: theme.textTheme.labelSmall!.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textScaler: MediaQuery.textScalerOf(context),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 16,
          runSpacing: 4,
          children: [
            key(incomeColour, 'Income'),
            key(spendingColour, 'Spending'),
          ],
        ),
      ],
    );
  }
}

@visibleForTesting
class BarPainter extends CustomPainter {
  BarPainter({
    required this.income,
    required this.spending,
    required this.months,
    required this.top,
    required this.topText,
    required this.halfText,
    required this.incomeColour,
    required this.spendingColour,
    required this.gridColour,
    required this.textStyle,
    required this.textScaler,
  });

  final List<int> income;
  final List<int> spending;
  final List<String> months;
  final int top;
  final String topText;
  final String halfText;
  final Color incomeColour;
  final Color spendingColour;
  final Color gridColour;
  final TextStyle textStyle;

  /// The system text size: every label follows it.
  final TextScaler textScaler;

  TextPainter _text(String s) => TextPainter(
    text: TextSpan(text: s, style: textStyle),
    textDirection: TextDirection.ltr,
    textScaler: textScaler,
  )..layout();

  /// The labels under the bars: short names when the widest fits a slot of
  /// [slot] points, else first letters.
  List<String> monthLabels(double slot) {
    final widths = [
      for (final m in months)
        () {
          final t = _text(m);
          final w = t.width;
          t.dispose();
          return w;
        }(),
    ];
    final fits = widths.isEmpty || widths.reduce(max) + 2 <= slot;
    return [for (final m in months) fits || m.isEmpty ? m : m.characters.first];
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (months.isEmpty) return;
    final topLabel = _text(topText);
    final halfLabel = _text(halfText);
    // The value labels sit in their own column on the left, so no bar
    // covers them.
    final left = max(topLabel.width, halfLabel.width) + 6;
    final slot = (size.width - left) / months.length;
    final labels = [for (final m in monthLabels(slot)) _text(m)];
    // Room for half the top label above the top line.
    final topSpace = topLabel.height / 2 + 2;
    final labelSpace = labels.first.height + 4;
    final chartHeight = size.height - labelSpace - topSpace;
    final base = topSpace + chartHeight;
    final grid = Paint()
      ..color = gridColour
      ..strokeWidth = 1;
    for (final y in [topSpace, topSpace + chartHeight / 2, base]) {
      canvas.drawLine(Offset(left, y), Offset(size.width, y), grid);
    }
    for (final (label, y) in [
      (topLabel, topSpace),
      (halfLabel, topSpace + chartHeight / 2),
    ]) {
      label.paint(canvas, Offset(left - 6 - label.width, y - label.height / 2));
    }
    // Scaled to the top label, so the tallest bar meets it.
    final heights = barHeights([top, ...income, ...spending], chartHeight);
    final inc = heights.sublist(1, 1 + income.length);
    final sp = heights.sublist(1 + income.length);
    final bar = slot * 0.32;
    for (var i = 0; i < months.length; i++) {
      final x = left + slot * i + slot * 0.15;
      canvas
        ..drawRect(
          Rect.fromLTWH(x, base - inc[i], bar, inc[i]),
          Paint()..color = incomeColour,
        )
        ..drawRect(
          Rect.fromLTWH(x + bar, base - sp[i], bar, sp[i]),
          Paint()..color = spendingColour,
        );
      labels[i].paint(
        canvas,
        Offset(left + slot * i + (slot - labels[i].width) / 2, base + 2),
      );
    }
    for (final t in [...labels, topLabel, halfLabel]) {
      t.dispose();
    }
  }

  @override
  bool shouldRepaint(BarPainter old) =>
      old.income != income ||
      old.spending != spending ||
      old.top != top ||
      old.textScaler != textScaler;
}
