import 'dart:math';

/// A donut segment, in radians.
final class Segment {
  const Segment(this.start, this.sweep);
  final double start;
  final double sweep;
}

/// One segment per value, from the top, clockwise, each in proportion to
/// its value. With more than one positive value, [gap] is taken off the end
/// of each positive segment. A value of zero or below gets no sweep and does
/// not move the others. Nothing to draw gives no segments.
List<Segment> donutSegments(List<int> values, {double gap = 0.02}) {
  final total = values.where((v) => v > 0).fold(0, (s, v) => s + v);
  if (total == 0) return const [];
  final gaps = values.where((v) => v > 0).length > 1;
  var at = -pi / 2;
  return [
    for (final v in values)
      if (v <= 0)
        Segment(at, 0)
      else
        () {
          final share = 2 * pi * v / total;
          final s = Segment(at, gaps ? max(0.0, share - gap) : share);
          at += share;
          return s;
        }(),
  ];
}

/// Each value scaled so the largest is [maxHeight]; all zeros stay zero.
List<double> barHeights(List<int> values, double maxHeight) {
  final top = values.fold(0, max);
  return [for (final v in values) top <= 0 ? 0 : maxHeight * v / top];
}

/// The smallest 1, 2 or 5 times a power of ten that is at least [value]:
/// the chart's top label. 0 gives 0.
int niceCeiling(int value) {
  if (value <= 0) return 0;
  for (var p = 1; ; p *= 10) {
    for (final m in const [1, 2, 5]) {
      if (m * p >= value) return m * p;
    }
  }
}

/// Where the income and spending chart starts: the first month with any
/// income or spending, but never later than [keep] months from the end, so
/// a short history is not squeezed into the last few slots of a year. No
/// data at all starts at 0.
int firstMonthToShow(List<int> income, List<int> spending, {int keep = 3}) {
  final n = income.length;
  for (var i = 0; i < n; i++) {
    if (income[i] != 0 || spending[i] != 0) return min(i, max(0, n - keep));
  }
  return 0;
}
