import 'package:material_ui/material_ui.dart';

import '../../data/chart_math.dart';

/// Two bars per month: income in the primary colour, spending in the error
/// colour, month labels under them and one top label. [label] states the
/// figures in words.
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
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: SizedBox(
        height: 220,
        child: CustomPaint(
          size: Size.infinite,
          painter: _BarPainter(
            income: income,
            spending: spending,
            months: months,
            top: top,
            topText: topLabel(top),
            incomeColour: theme.colorScheme.primary,
            spendingColour: theme.colorScheme.error,
            textStyle: theme.textTheme.labelSmall!.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  _BarPainter({
    required this.income,
    required this.spending,
    required this.months,
    required this.top,
    required this.topText,
    required this.incomeColour,
    required this.spendingColour,
    required this.textStyle,
  });

  final List<int> income;
  final List<int> spending;
  final List<String> months;
  final int top;
  final String topText;
  final Color incomeColour;
  final Color spendingColour;
  final TextStyle textStyle;

  TextPainter _text(String s, double maxWidth) => TextPainter(
    text: TextSpan(text: s, style: textStyle),
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: maxWidth);

  @override
  void paint(Canvas canvas, Size size) {
    const labelSpace = 18.0, topSpace = 16.0;
    final chartHeight = size.height - labelSpace - topSpace;
    _text(topText, size.width).paint(canvas, Offset.zero);
    // Scaled to the top label, so the tallest bar meets it.
    final heights = barHeights([top, ...income, ...spending], chartHeight);
    final inc = heights.sublist(1, 1 + income.length);
    final sp = heights.sublist(1 + income.length);
    final slot = size.width / months.length;
    final bar = slot * 0.32;
    final base = topSpace + chartHeight;
    for (var i = 0; i < months.length; i++) {
      final x = slot * i + slot * 0.15;
      canvas
        ..drawRect(
          Rect.fromLTWH(x, base - inc[i], bar, inc[i]),
          Paint()..color = incomeColour,
        )
        ..drawRect(
          Rect.fromLTWH(x + bar, base - sp[i], bar, sp[i]),
          Paint()..color = spendingColour,
        );
      final label = _text(months[i], slot);
      label.paint(
        canvas,
        Offset(slot * i + (slot - label.width) / 2, base + 2),
      );
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.income != income || old.spending != spending || old.top != top;
}
