import 'dart:convert';

import 'package:coinbree/data/money.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/number_symbols_data.dart';

// Stored amounts depend on this table. If this fails after an intl upgrade,
// do not update the value: find which currency changed and plan a data
// migration first.
const decimalsFingerprint =
    '6ffc69cd2fd5e2ff21fe591e3367aaf1c695f9da14033aa987d0d68d44a2506d';

void main() {
  test('decimalsFor', () {
    const want = {
      'USD': 2, 'PHP': 2, 'EUR': 2, 'JPY': 0, 'KRW': 0, 'KWD': 3, 'BHD': 3,
      'ZZZ': 2, //
    };
    want.forEach((c, d) => expect(decimalsFor(c), d, reason: c));
  });

  test('the decimals table has not changed', () {
    final keys = currencyFractionDigits.keys.toList()..sort();
    final s = keys.map((k) => '$k=${currencyFractionDigits[k]}').join(',');
    expect(sha256.convert(utf8.encode(s)).toString(), decimalsFingerprint);
  });

  test('parseAmount, two decimals', () {
    const want = {
      '250': 25000, '250.5': 25050, '250.50': 25050, '0.05': 5, '.5': 50,
      '5.': 500, '1,5': 150, '0': 0, '12': 1200, //
    };
    want.forEach((t, v) => expect(parseAmount(t, 2), v, reason: t));
  });

  test('parseAmount, no decimals', () {
    expect(parseAmount('1234', 0), 1234);
    expect(parseAmount('12.5', 0), isNull);
    expect(parseAmount('12.', 0), 12);
  });

  test('parseAmount, three decimals', () {
    expect(parseAmount('1.234', 3), 1234);
    expect(parseAmount('1.2345', 3), isNull);
    expect(parseAmount('1', 3), 1000);
  });

  test('parseAmount rejects', () {
    for (final t in [
      '', '.', '-5', '+5', '1 000', '1,000.00', '1.2.3', 'abc', '1e3',
      '12.345', //
    ]) {
      expect(parseAmount(t, 2), isNull, reason: t);
    }
  });

  test('parseAmount trims', () {
    expect(parseAmount(' 12 ', 2), 1200);
  });

  test('parseAmount rejects an amount that is too large', () {
    expect(parseAmount('9999999999999999', 0), isNull);
    expect(parseAmount('9999999999999.99', 2), 999999999999999);
  });

  test('formatAmount', () {
    expect(formatAmount(25000, 'PHP', locale: 'en_US'), '₱250.00');
    expect(formatAmount(5, 'USD', locale: 'en_US'), r'$0.05');
    expect(formatAmount(1234, 'JPY', locale: 'en_US'), '¥1,234');
    expect(formatAmount(1500, 'KWD', locale: 'en_US'), endsWith('1.500'));
    final neg = formatAmount(-25000, 'USD', locale: 'en_US');
    expect(neg, contains('250.00'));
    expect(neg, contains('-'));
  });

  test('formatAmount keeps large amounts exact', () {
    expect(
      formatAmount(999999999999999, 'USD', locale: 'en_US'),
      r'$9,999,999,999,999.99',
    );
  });

  test('formatAmount rejects an amount beyond the limit', () {
    expect(
      () => formatAmount(1000000000000000, 'USD', locale: 'en_US'),
      throwsArgumentError,
    );
  });

  test('formatPlain', () {
    expect(formatPlain(25000, 'PHP'), '250.00');
    expect(formatPlain(5, 'USD'), '0.05');
    expect(formatPlain(1234, 'JPY'), '1234');
    expect(formatPlain(1500, 'KWD'), '1.500');
    expect(formatPlain(0, 'USD'), '0.00');
    expect(formatPlain(-150, 'USD'), '-1.50');
  });

  test('parse and formatPlain round trip', () {
    for (final c in ['USD', 'JPY', 'KWD']) {
      for (final n in [0, 1, 99, 100, 123456]) {
        expect(parseAmount(formatPlain(n, c), decimalsFor(c)), n);
      }
    }
  });

  group('parseSignedDecimal', () {
    (int, bool)? p(String t, [int d = 2]) {
      final r = parseSignedDecimal(t, d);
      return r == null ? null : (r.minor, r.rounded);
    }

    test('the examples of the import document', () {
      expect(p('-250'), (-25000, false));
      expect(p('1234.5'), (123450, false));
      expect(p('0'), (0, false));
      expect(p('-0.05'), (-5, false));
      expect(p('19.99'), (1999, false));
    });

    test('too many decimals round half up', () {
      expect(p('1.005'), (101, true));
      expect(p('1.004'), (100, true));
      expect(p('-1.005'), (-101, true));
      expect(p('2.675'), (268, true));
    });

    test('extra zeros are not rounding', () {
      expect(p('1.500'), (150, false));
    });

    test('no decimals', () {
      expect(p('12.5', 0), (13, true));
      expect(p('12.4', 0), (12, true));
      expect(p('12', 0), (12, false));
    });

    test('three decimals', () {
      expect(p('1.2345', 3), (1235, true));
      expect(p('1.2', 3), (1200, false));
    });

    test('a plus sign and missing digits', () {
      expect(p('+5'), (500, false));
      expect(p('.5'), (50, false));
      expect(p('5.'), (500, false));
      expect(p('-.5'), (-50, false));
      expect(p(' 7 '), (700, false));
    });

    test('minus zero is zero', () {
      expect(p('-0'), (0, false));
      expect(p('-0.00'), (0, false));
    });

    test('not a number', () {
      for (final t in [
        '',
        '-',
        '.',
        '1,5',
        '1 000',
        '1e3',
        'abc',
        '1.2.3',
        '--5',
        '-.',
      ]) {
        expect(p(t), isNull, reason: t);
      }
    });

    test('too large', () {
      expect(p('99999999999999999'), isNull);
      expect(p('9999999999999.99'), (999999999999999, false));
      expect(p('9999999999999.995'), isNull);
    });

    test('a long tail of nines carries correctly', () {
      expect(p('0.999'), (100, true));
      expect(p('9.995'), (1000, true));
    });
  });

  group('groupTyped', () {
    test('groups the digits before the separator', () {
      for (final (typed, shown) in [
        ('', ''),
        ('0', '0'),
        ('125000', '125,000'),
        ('1234.5', '1,234.5'),
        ('1234,5', '1,234.5'),
        ('1234.', '1,234.'),
        ('.5', '.5'),
        ('1000000.25', '1,000,000.25'),
      ]) {
        expect(groupTyped(typed, locale: 'en_US'), shown, reason: typed);
      }
    });

    test('uses the locale symbols', () {
      expect(groupTyped('1234.5', locale: 'de_DE'), '1.234,5');
    });
  });
}
