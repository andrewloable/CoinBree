import 'dart:math';

final _secure = Random.secure();

/// A UUID version 7: 48 bits of Unix milliseconds, then random bits, so IDs
/// made later sort later.
String newId({int Function()? nowMs, Random? random}) {
  final r = random ?? _secure;
  final t = (nowMs ?? () => DateTime.now().millisecondsSinceEpoch)();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  for (var i = 0; i < 6; i++) {
    b[i] = (t >> (8 * (5 - i))) & 0xff;
  }
  b[6] = 0x70 | (b[6] & 0x0f);
  b[8] = 0x80 | (b[8] & 0x3f);
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}
