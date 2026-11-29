/// A hybrid logical clock: wall milliseconds times 1,000 plus a counter,
/// raised above any value seen. Never goes backwards, never repeats.
final class HlcClock {
  HlcClock({required this._nowMs, this._last = 0});

  final int Function() _nowMs;
  int _last;

  /// The highest value given out or observed.
  int get last => _last;

  int next() {
    final wall = _nowMs() * 1000;
    return _last = wall > _last ? wall : _last + 1;
  }

  void observe(int hlc) {
    if (hlc > _last) _last = hlc;
  }

  /// True when [hlc] is more than [limit] ahead of this device's clock.
  bool isFarAhead(int hlc, {Duration limit = const Duration(days: 1)}) =>
      hlc ~/ 1000 - _nowMs() > limit.inMilliseconds;
}
