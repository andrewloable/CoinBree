import 'package:coinbree/sync/hlc.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late int now;
  HlcClock clock() => HlcClock(nowMs: () => now);

  test('next is the wall clock times 1000', () {
    now = 1700000000000;
    expect(clock().next(), 1700000000000000);
  });

  test('two calls in the same millisecond differ by one', () {
    now = 1700000000000;
    final c = clock();
    expect(c.next(), 1700000000000000);
    expect(c.next(), 1700000000000001);
  });

  test('next never goes backwards when the wall clock does', () {
    now = 2000;
    final c = clock();
    final first = c.next();
    now = 1000;
    expect(c.next(), first + 1);
  });

  test('observe raises the clock', () {
    now = 1000;
    final c = clock()..observe(5000000000);
    expect(c.next(), 5000000001);
  });

  test('observe never lowers the clock', () {
    now = 2000;
    final c = clock();
    expect(c.next(), 2000000);
    c.observe(5);
    expect(c.last, 2000000);
  });

  test('last starts from the given value', () {
    expect(HlcClock(last: 77, nowMs: () => 0).next(), 78);
  });

  test('1000 calls are strictly increasing', () {
    now = 1700000000000;
    final c = clock();
    var prev = c.next();
    for (var i = 0; i < 1000; i++) {
      final v = c.next();
      expect(v, greaterThan(prev));
      prev = v;
    }
  });

  test('isFarAhead', () {
    now = 1000000;
    final c = clock();
    int ahead(Duration d) => (now + d.inMilliseconds) * 1000;
    expect(c.isFarAhead(ahead(const Duration(hours: 1))), isFalse);
    expect(c.isFarAhead(ahead(const Duration(days: 1))), isFalse);
    expect(c.isFarAhead(ahead(const Duration(days: 1, seconds: 1))), isTrue);
    expect(c.isFarAhead(500 * 1000), isFalse);
  });
}
