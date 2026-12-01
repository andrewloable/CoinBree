import 'package:coinbree/data/money.dart';
import 'package:coinbree/data/rates.dart';
import 'package:flutter_test/flutter_test.dart';

Rate rate(String t) => parseRate(t)!;

int convert(int minor, String from, String r, String main) =>
    convertMinor(minor, from: from, rate: rate(r), main: main);

void main() {
  test('parseRate accepts', () {
    for (final (input, text) in [
      ('56', '56'),
      ('56.25', '56.25'),
      ('0.0178', '0.0178'),
      ('56,25', '56.25'),
      ('1.50', '1.5'),
      ('007', '7'),
      ('.5', '0.5'),
      (' 2.0 ', '2'),
      ('1.0000000001', '1.0000000001'),
      ('999999999999', '999999999999'),
    ]) {
      expect(parseRate(input)?.text, text, reason: input);
    }
    expect(rate('56.25').numerator, BigInt.from(5625));
    expect(rate('56.25').scale, 2);
  });

  test('parseRate rejects', () {
    for (final input in [
      '',
      ' ',
      '0',
      '0.0',
      '-1',
      'abc',
      '1.2.3',
      '1e3',
      '.',
      '1.${'1' * 11}',
      '1' * 13,
    ]) {
      expect(parseRate(input), isNull, reason: input);
    }
  });

  test(
    'same decimals',
    () => expect(convert(1000, 'USD', '56.25', 'PHP'), 56250),
  );

  test('from two decimals to none', () {
    expect(convert(1000, 'USD', '150', 'JPY'), 1500);
  });

  test(
    'from none to two',
    () => expect(convert(1500, 'JPY', '0.0067', 'USD'), 1005),
  );

  test('from three decimals to two', () {
    expect(convert(1500, 'KWD', '3.25', 'USD'), 488);
  });

  test('rounding is half up', () {
    expect(convert(1, 'USD', '0.5', 'EUR'), 1);
    expect(convert(1, 'USD', '0.4', 'EUR'), 0);
  });

  test('a negative amount keeps its sign and rounds on the magnitude', () {
    expect(convert(-1, 'USD', '0.5', 'EUR'), -1);
    expect(convert(-1500, 'KWD', '3.25', 'USD'), -488);
  });

  test(
    'zero converts to zero',
    () => expect(convert(0, 'USD', '56.25', 'PHP'), 0),
  );

  test('a rate of 1 changes nothing when the decimals are equal', () {
    expect(convert(123456, 'USD', '1', 'EUR'), 123456);
  });

  test('large amounts stay exact', () {
    const m = 999999999999999;
    final exact =
        (BigInt.from(m) * BigInt.from(10000000001) + BigInt.from(5000000000)) ~/
        BigInt.from(10000000000);
    expect(BigInt.from(convert(m, 'USD', '1.0000000001', 'EUR')), exact);
  });

  test('a result beyond the limit is refused', () {
    expect(
      () => convert(maxAmountMinor, 'USD', '1001', 'EUR'),
      throwsArgumentError,
    );
  });

  test('no floating point is involved', () {
    expect(convert(10, 'USD', '0.1', 'EUR'), 1);
    var sum = 0;
    for (var i = 0; i < 3; i++) {
      sum += convert(10, 'USD', '0.1', 'EUR');
    }
    expect(sum, 3);
  });
}
