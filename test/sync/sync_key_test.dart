import 'dart:math';
import 'dart:typed_data';

import 'package:coinbree/sync/sync_key.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List hex(String h) => Uint8List.fromList([
  for (var i = 0; i < h.length; i += 2)
    int.parse(h.substring(i, i + 2), radix: 16),
]);

final rows = [
  (
    hex('00' * 16),
    '0000000000000000000000000000',
    '0000-0000-0000-0000-0000-0000-0000',
  ),
  (
    hex('000102030405060708090a0b0c0d0e0f'),
    '000G40R40M30E209185GR38E1W73',
    '000G-40R4-0M30-E209-185G-R38E-1W73',
  ),
  (
    hex('ff' * 16),
    'ZZZZZZZZZZZZZZZZZZZZZZZZZWJH',
    'ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZWJH',
  ),
  (
    hex('a55a' * 8),
    'MNDAAPN5BAJNN9ATMNDAAPN5B8YS',
    'MNDA-APN5-BAJN-N9AT-MNDA-APN5-B8YS',
  ),
];

List<String> allCompacts() => [
  for (final r in rows) r.$2,
  for (var n = 1; n <= 20; n++) SyncKey.generate(Random(n)).compact,
];

void main() {
  test('known keys encode', () {
    for (final r in rows) {
      final key = SyncKey(r.$1);
      expect(key.compact, r.$2);
      expect(key.text, r.$3);
    }
  });

  test('known keys parse', () {
    for (final r in rows) {
      expect(SyncKey.parse(r.$3).bytes, r.$1);
    }
  });

  test('parse accepts lower case, spaces and missing hyphens', () {
    expect(SyncKey.parse('000g40r4 0m30e209185gr38e1w73').bytes, rows[1].$1);
  });

  test('parse reads I and L as 1 and O as 0', () {
    expect(SyncKey.parse(rows[1].$3.replaceAll('1', 'I')).bytes, rows[1].$1);
    expect(SyncKey.parse(rows[1].$3.replaceAll('1', 'L')).bytes, rows[1].$1);
    expect(SyncKey.parse(rows[0].$3.replaceAll('0', 'O')).bytes, rows[0].$1);
  });

  test('every single wrong character is rejected', () {
    for (final c in allCompacts()) {
      for (var i = 0; i < 28; i++) {
        for (final ch in crockfordAlphabet.split('')) {
          if (ch == c[i]) continue;
          final bad = c.replaceRange(i, i + 1, ch);
          expect(
            () => SyncKey.parse(bad),
            throwsFormatException,
            reason: 'position $i, character $ch',
          );
        }
      }
    }
  });

  test('every swap of two neighbouring key characters is rejected', () {
    for (final c in allCompacts()) {
      for (var i = 0; i <= 24; i++) {
        if (c[i] == c[i + 1]) continue;
        final bad = c.replaceRange(i, i + 2, '${c[i + 1]}${c[i]}');
        expect(
          () => SyncKey.parse(bad),
          throwsFormatException,
          reason: 'swap at $i',
        );
      }
    }
  });

  test('wrong length is rejected', () {
    expect(
      () => SyncKey.parse(rows[1].$2.substring(0, 27)),
      throwsFormatException,
    );
    expect(() => SyncKey.parse('${rows[1].$2}0'), throwsFormatException);
  });

  test('a character outside the alphabet is rejected', () {
    for (final ch in ['U', '*']) {
      expect(
        () => SyncKey.parse(rows[1].$2.replaceRange(5, 6, ch)),
        throwsFormatException,
      );
    }
  });

  test('a check value of 1021 or more is rejected', () {
    expect(
      () => SyncKey.parse('${rows[0].$2.substring(0, 26)}ZZ'),
      throwsFormatException,
    );
  });

  test('non-zero padding bits are rejected', () {
    expect(() => SyncKey.parse('${'0' * 25}10T'), throwsFormatException);
  });

  test('generate gives 16 bytes and uses the given random', () {
    final a = SyncKey.generate(Random(1));
    expect(a.bytes.length, 16);
    expect(SyncKey.generate(Random(1)), a);
    expect(SyncKey.generate(Random(2)), isNot(a));
    expect(SyncKey.generate().bytes.length, 16);
  });

  test('the constructor rejects a wrong length', () {
    expect(() => SyncKey(Uint8List(15)), throwsArgumentError);
  });

  test('toString hides the key', () {
    final key = SyncKey(rows[1].$1);
    expect(key.toString(), isNot(contains(key.compact)));
    expect(key.toString(), 'SyncKey(hidden)');
  });

  test('equality is by bytes', () {
    final a = SyncKey(hex('000102030405060708090a0b0c0d0e0f'));
    final b = SyncKey(hex('000102030405060708090a0b0c0d0e0f'));
    expect(a, b);
    expect(a.hashCode, b.hashCode);
  });

  test('the key copies its bytes', () {
    final source = Uint8List(16);
    final key = SyncKey(source);
    source[0] = 1;
    expect(key.bytes[0], 0);
  });

  test('base32Decode rejects a wrong length', () {
    expect(() => base32Decode('00', 16), throwsFormatException);
  });
}
