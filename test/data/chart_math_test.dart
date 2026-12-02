import 'dart:math';

import 'package:coinbree/data/chart_math.dart';
import 'package:flutter_test/flutter_test.dart';

Matcher near(double v) => closeTo(v, 1e-9);

void main() {
  test('one value is a full circle', () {
    final s = donutSegments([5]).single;
    expect(s.start, near(-pi / 2));
    expect(s.sweep, near(2 * pi));
  });

  test('two equal values are two halves, each less the gap', () {
    final s = donutSegments([1, 1]);
    expect(s[0].sweep, near(pi - 0.02));
    expect(s[1].sweep, near(pi - 0.02));
    expect(s[0].start, near(-pi / 2));
    expect(s[1].start, near(pi / 2));
  });

  test('sweeps are proportional', () {
    final s = donutSegments([1, 3]);
    expect(s[1].sweep + 0.02, near(3 * (s[0].sweep + 0.02)));
  });

  test('the segments and gaps cover the circle exactly', () {
    final s = donutSegments([3, 5, 7, 11]);
    expect(s.fold<double>(0, (t, x) => t + x.sweep + 0.02), near(2 * pi));
    for (var i = 1; i < s.length; i++) {
      expect(s[i].start, near(s[i - 1].start + s[i - 1].sweep + 0.02));
    }
  });

  test('zeros get no sweep and do not shift the others', () {
    final with0 = donutSegments([1, 0, 1, -4]);
    final without = donutSegments([1, 1]);
    expect(with0.length, 4);
    expect((with0[1].sweep, with0[3].sweep), (0, 0));
    expect(with0[0].sweep, near(without[0].sweep));
    expect(with0[2].start, near(without[1].start));
    expect(with0[2].sweep, near(without[1].sweep));
  });

  test('one value among zeros is a full circle without a gap', () {
    final s = donutSegments([0, 4, 0]);
    expect(s[1].sweep, near(2 * pi));
  });

  test('empty and all-zero lists give no segments', () {
    expect(donutSegments([]), isEmpty);
    expect(donutSegments([0, 0]), isEmpty);
  });

  test('barHeights scales to the largest', () {
    final h = barHeights([50, 100, 0], 200);
    expect(h[0], near(100));
    expect(h[1], near(200));
    expect(h[2], near(0));
  });

  test('barHeights of all zeros is all zeros', () {
    expect(barHeights([0, 0, 0], 200), [0, 0, 0]);
    expect(barHeights([], 200), isEmpty);
  });

  test('niceCeiling', () {
    for (final (v, want) in [
      (0, 0), (1, 1), (3, 5), (7, 10), (10, 10), (11, 20), (450, 500),
      (501, 1000), (2, 2), (200000, 200000), (200001, 500000), //
    ]) {
      expect(niceCeiling(v), want, reason: '$v');
    }
  });

  group('firstMonthToShow', () {
    test('starts at the first month with data, keeping at least three', () {
      expect(firstMonthToShow([0, 0, 0, 0, 5, 6], [0, 0, 0, 0, 0, 7]), 3);
      expect(
        firstMonthToShow([
          0,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
          4,
          5,
          6,
        ], List.filled(12, 0)),
        9,
      );
    });

    test('data in the first month shows every month', () {
      expect(firstMonthToShow([1, 0, 0], [0, 0, 0]), 0);
      expect(firstMonthToShow([0, 0, 0, 0], [2, 0, 0, 0]), 0);
    });

    test('no data shows every month', () {
      expect(firstMonthToShow([0, 0, 0, 0], [0, 0, 0, 0]), 0);
    });

    test('spending alone counts', () {
      expect(firstMonthToShow([0, 0, 0, 0, 0], [0, 0, 3, 0, 0]), 2);
    });
  });
}
