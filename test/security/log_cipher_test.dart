import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:coinbree/security/log_cipher.dart';
import 'package:coinbree/security/sodium_loader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sodium/sodium_sumo.dart';

void main() {
  late SodiumSumo sodium;
  late LogCipher a;
  late LogCipher b;

  setUpAll(() async {
    sodium = await loadSodium();
  });

  setUp(() {
    a = LogCipher(sodium, Uint8List.fromList(List.filled(32, 1)));
    b = LogCipher(sodium, Uint8List.fromList(List.filled(32, 2)));
  });

  tearDown(() {
    a.dispose();
    b.dispose();
  });

  Uint8List bytes(int n) =>
      Uint8List.fromList(List.generate(n, (i) => (i * 7) & 0xff));

  test('round trip', () {
    for (final n in [0, 1, 100000]) {
      expect(a.open(a.seal(bytes(n))), bytes(n), reason: '$n bytes');
    }
  });

  test('the sealed form is 40 bytes longer than the plain form', () {
    expect(a.seal(bytes(10)).length, 50);
  });

  test('sealing the same bytes twice gives different results', () {
    expect(a.seal(bytes(10)), isNot(a.seal(bytes(10))));
  });

  test('a changed byte makes it fail to decrypt', () {
    final sealed = a.seal(bytes(100));
    for (final i in [0, 30, sealed.length - 1]) {
      final changed = Uint8List.fromList(sealed)..[i] ^= 1;
      expect(a.open(changed), isNull, reason: 'byte $i');
    }
  });

  test('the wrong key fails', () {
    expect(b.open(a.seal(bytes(10))), isNull);
  });

  test('a truncated entry fails', () {
    final sealed = a.seal(bytes(10));
    expect(a.open(sealed.sublist(0, sealed.length - 1)), isNull);
    expect(a.open(Uint8List(39)), isNull);
    expect(a.open(Uint8List(0)), isNull);
  });

  test('garbage fails', () {
    final r = Random(5);
    final junk = Uint8List.fromList(List.generate(200, (_) => r.nextInt(256)));
    expect(a.open(junk), isNull);
  });

  test('a wrong key length is rejected', () {
    expect(() => LogCipher(sodium, Uint8List(31)), throwsArgumentError);
  });

  test('the plain text is not in the sealed bytes', () {
    final marker = utf8.encode('coinbree-plain-marker-0123456789');
    final sealed = a.seal(Uint8List.fromList(marker));
    expect(latin1.decode(sealed).contains(latin1.decode(marker)), isFalse);
  });

  test('loadSodium returns the same instance', () async {
    expect(identical(await loadSodium(), sodium), isTrue);
  });

  test('open after dispose', () async {
    final c = LogCipher(sodium, Uint8List(32));
    final sealed = c.seal(bytes(5));
    c.dispose();
    expect(c.open(sealed), isNull);
  });

  test('seal after dispose', () {
    final c = LogCipher(sodium, Uint8List(32))..dispose();
    expect(() => c.seal(bytes(5)), throwsStateError);
  });

  test('dispose twice', () {
    LogCipher(sodium, Uint8List(32))
      ..dispose()
      ..dispose();
  });
}
