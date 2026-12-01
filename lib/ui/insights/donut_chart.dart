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
        painter: _DonutPainter(
          donutSegments(values),
          colours,
          centre,
          Theme.of(context).textTheme.titleMedium!
              .copyWith(color: Theme.of(context).colorScheme.onSurface),
        ),
      ),
    ),
  );
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.segments, this.colours, this.centre, this.style);

  final List<Segment> segments;
  final List<Color> colours;
  final String centre;
  final TextStyle style;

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
    final text = TextPainter(
      text: TextSpan(text: centre, style: style),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout(maxWidth: rect.width - stroke);
    text.paint(
      canvas,
      size.center(Offset.zero) - Offset(text.width / 2, text.height / 2),
    );
  }

  @override
  bool shouldRepaint(_DonutPainter old) =>
      old.segments != segments || old.centre != centre || old.style != style;
}
