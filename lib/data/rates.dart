import 'money.dart';

/// A typed-in rate: how many units of the main currency one unit of another
/// currency is worth, as [numerator] / 10^[scale]. Never a double, so every
/// device computes exactly the same total from the same rows.
final class Rate {
  const Rate(this.numerator, this.scale);

  final BigInt numerator;
  final int scale;

  /// The canonical form: no leading zeros except one before the point, no
  /// trailing zeros after it, no point without decimals.
  String get text {
    final digits = numerator.toString().padLeft(scale + 1, '0');
    final whole = digits.substring(0, digits.length - scale);
    final frac = digits
        .substring(digits.length - scale)
        .replaceAll(RegExp(r'0+$'), '');
    return frac.isEmpty ? whole : '$whole.$frac';
  }
}

final _rate = RegExp(r'^(\d{0,12})(?:[.,](\d{0,10}))?$');

/// Digits with at most one . or , (at most 12 before it, 10 after), above
/// zero; anything else is null.
Rate? parseRate(String text) {
  final m = _rate.firstMatch(text.trim());
  if (m == null) return null;
  final whole = m.group(1)!, frac = m.group(2) ?? '';
  if (whole.isEmpty && frac.isEmpty) return null;
  final n = BigInt.parse('$whole$frac');
  if (n == BigInt.zero) return null;
  // Trailing zeros after the point add nothing.
  var numerator = n, scale = frac.length;
  final ten = BigInt.from(10);
  while (scale > 0 && numerator % ten == BigInt.zero) {
    numerator ~/= ten;
    scale--;
  }
  return Rate(numerator, scale);
}

BigInt _pow10(int e) => BigInt.from(10).pow(e);

/// [minor] units of [from] in minor units of [main] at [rate]: m * r *
/// 10^(D - d), rounded half up on the magnitude, keeping the sign.
int convertMinor(
  int minor, {
  required String from,
  required Rate rate,
  required String main,
}) {
  final shift = decimalsFor(main) - decimalsFor(from);
  final top =
      BigInt.from(minor.abs()) * rate.numerator * _pow10(shift > 0 ? shift : 0);
  final bottom = _pow10(rate.scale) * _pow10(shift < 0 ? -shift : 0);
  final magnitude = (top * BigInt.two + bottom) ~/ (bottom * BigInt.two);
  if (magnitude > BigInt.from(maxAmountMinor) * BigInt.from(1000)) {
    throw ArgumentError.value(minor, 'minor', 'converts beyond the limit');
  }
  final r = magnitude.toInt();
  return minor < 0 ? -r : r;
}
