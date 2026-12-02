import 'package:material_ui/material_ui.dart';

import '../../data/chart_math.dart';

/// One arc per value in its colour, the total in the middle. The arithmetic
/// is in chart_math; this only draws. [label] states the figures in words.
class DonutChart extends StatelessWidget {
  const DonutChart({
    super.key,
    required this.values,
    required this.colours,
    required this.centre,
    required this.label,
  });

  final List<int> values;
  final List<Color> colours;
  final String centre;
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    excludeSemantics: true,
    child: AspectRatio(
      aspectRatio: 1,
      child: CustomPaint(
        painter: DonutPainter(
          donutSegments(values),
          colours,
          centre,
          Theme.of(context).textTheme.titleMedium!
              .copyWith(color: Theme.of(context).colorScheme.onSurface),
          MediaQuery.textScalerOf(context),
        ),
      ),
    ),
  );
}

@visibleForTesting
class DonutPainter extends CustomPainter {
  DonutPainter(
    this.segments,
    this.colours,
    this.centre,
    this.style,
    this.textScaler,
  );

  final List<Segment> segments;
  final List<Color> colours;
  final String centre;
  final TextStyle style;

  /// The system text size: the total in the middle follows it.
  final TextScaler textScaler;

  /// The total laid out to fit inside [hole]: at full size if it fits, else
  /// smaller, down to 0.6 times. It is never cut.
  TextPainter centreText(double hole) {
    for (var f = 1.0; ; f -= 0.1) {
      final t = TextPainter(
        text: TextSpan(
          text: centre,
          style: style.copyWith(fontSize: style.fontSize! * f),
        ),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
        textScaler: textScaler,
      )..layout();
      if (t.width <= hole || f <= 0.65) return t;
      t.dispose();
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    final stroke = side * 0.14;
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: (side - stroke) / 2,
    );
    for (var i = 0; i < segments.length; i++) {
      if (segments[i].sweep == 0) continue;
      canvas.drawArc(
        rect,
        segments[i].start,
        segments[i].sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = colours[i],
      );
    }
    final text = centreText(rect.width - stroke);
    text.paint(
      canvas,
      size.center(Offset.zero) - Offset(text.width / 2, text.height / 2),
    );
    text.dispose();
  }

  @override
  bool shouldRepaint(DonutPainter old) =>
      old.segments != segments ||
      old.centre != centre ||
      old.style != style ||
      old.textScaler != textScaler;
}
