import 'dart:math';

import 'package:coinbree/data/ids.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('has the UUID shape', () {
    final id = newId();
    expect(id.length, 36);
    for (var i = 0; i < 36; i++) {
      if ([8, 13, 18, 23].contains(i)) {
        expect(id[i], '-');
      } else {
        expect('0123456789abcdef'.contains(id[i]), isTrue, reason: id);
      }
    }
  });

  test('is version 7', () => expect(newId()[14], '7'));

  test('has the RFC variant', () {
    expect(['8', '9', 'a', 'b'], contains(newId()[19]));
  });

  test('starts with the time', () {
    expect(newId(nowMs: () => 0x0123456789ab), startsWith('01234567-89ab-7'));
  });

  test('later IDs sort later', () {
    final a = newId(nowMs: () => 1000);
    final b = newId(nowMs: () => 1001);
    expect(a.compareTo(b), lessThan(0));
  });

  test('is deterministic with an injected random', () {
    int t() => 5;
    expect(
      newId(nowMs: t, random: Random(1)),
      newId(nowMs: t, random: Random(1)),
    );
    expect(
      newId(nowMs: t, random: Random(1)),
      isNot(newId(nowMs: t, random: Random(2))),
    );
  });

  test('does not repeat', () {
    expect({for (var i = 0; i < 10000; i++) newId()}.length, 10000);
  });
}
