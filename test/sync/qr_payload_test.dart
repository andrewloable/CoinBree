import 'dart:typed_data';

import 'package:coinbree/sync/qr_payload.dart';
import 'package:coinbree/sync/sync_key.dart';
import 'package:flutter_test/flutter_test.dart';

final seq = Uint8List.fromList(List.generate(16, (i) => i));
final k = SyncKey(seq);
final p = Uint8List.fromList(List.filled(32, 0xab));
const keyText = 'coinbree:k1:000G40R40M30E209185GR38E1W73';
final linkText = 'coinbree:l1:000G40R40M30E209185GR38E1W:${'ab' * 32}';

Matcher throwsQr(QrProblem problem) => throwsA(
  isA<QrPayloadException>().having((e) => e.problem, 'problem', problem),
);

void main() {
  test('key payload encodes', () {
    expect(KeyPayload(k).encode(), keyText);
  });

  test('key payload parses', () {
    final parsed = QrPayload.parse(keyText);
    expect(parsed, isA<KeyPayload>());
    expect((parsed as KeyPayload).key, k);
  });

  test('link payload encodes', () {
    expect(LinkPayload(seq, p).encode(), linkText);
  });

  test('link payload parses', () {
    final parsed = QrPayload.parse(linkText) as LinkPayload;
    expect(parsed.linkCode, seq);
    expect(parsed.publicKey, p);
  });

  test('link payload accepts upper-case hex', () {
    final upper = 'coinbree:l1:000G40R40M30E209185GR38E1W:${'AB' * 32}';
    expect((QrPayload.parse(upper) as LinkPayload).publicKey, p);
  });

  test('surrounding whitespace is ignored', () {
    expect(QrPayload.parse(' $keyText\n'), isA<KeyPayload>());
  });

  test('other QR codes are not CoinBree', () {
    for (final t in ['https://example.com', '']) {
      expect(() => QrPayload.parse(t), throwsQr(QrProblem.notCoinBree));
    }
  });

  test('a newer version is unknown', () {
    for (final t in [
      'coinbree:k2:anything',
      'coinbree:l9:x',
      'coinbree:z1:x',
    ]) {
      expect(() => QrPayload.parse(t), throwsQr(QrProblem.unknownVersion));
    }
  });

  test('a bad key body is malformed', () {
    final wrongCheck = '${keyText.substring(0, keyText.length - 1)}4';
    expect(() => QrPayload.parse(wrongCheck), throwsQr(QrProblem.malformed));
    expect(
      () => QrPayload.parse('coinbree:k1:${k.text}'),
      throwsQr(QrProblem.malformed),
    );
  });

  test('a bad link body is malformed', () {
    const code = '000G40R40M30E209185GR38E1W';
    for (final t in [
      'coinbree:l1:${code.substring(1)}:${'ab' * 32}',
      'coinbree:l1:$code:${('ab' * 32).substring(1)}',
      'coinbree:l1:$code${'ab' * 32}',
      'coinbree:l1:$code:${'ab' * 31}ag',
    ]) {
      expect(() => QrPayload.parse(t), throwsQr(QrProblem.malformed));
    }
  });

  test('a marker that is not a letter and digits is malformed', () {
    for (final t in ['coinbree:key:x', 'coinbree::x', 'coinbree:k1']) {
      expect(() => QrPayload.parse(t), throwsQr(QrProblem.malformed));
    }
  });

  test('LinkPayload rejects wrong lengths', () {
    expect(() => LinkPayload(Uint8List(15), p), throwsArgumentError);
    expect(() => LinkPayload(seq, Uint8List(31)), throwsArgumentError);
  });

  test('the exception does not show the text', () {
    try {
      QrPayload.parse('coinbree:k1:SECRETSECRET');
      fail('expected an exception');
    } on QrPayloadException catch (e) {
      expect(e.toString(), isNot(contains('SECRET')));
    }
  });

  test('both payloads stay under 120 characters', () {
    expect(KeyPayload(k).encode().length, 40);
    expect(LinkPayload(seq, p).encode().length, 103);
  });
}
