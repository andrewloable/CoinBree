import 'package:intl/intl.dart';
import 'package:intl/number_symbols_data.dart';

/// Money is an integer count of minor units: 250.00 in a two-decimal
/// currency is 25000. Never a double, except for display in [formatAmount].

/// Decimals of [currencyCode], from intl's table (pinned: stored amounts
/// depend on it).
int decimalsFor(String currencyCode) =>
    currencyFractionDigits[currencyCode] ?? currencyFractionDigits['DEFAULT']!;

/// 15 digits: the largest amount a double still shows exactly.
const maxAmountMinor = 999999999999999;

final _amount = RegExp(r'^(\d*)(?:[.,](\d*))?$');

int _pow10(int n) {
  var p = 1;
  for (var i = 0; i < n; i++) {
    p *= 10;
  }
  return p;
}

/// What a user typed, as minor units, or null when it is not an amount.
int? parseAmount(String text, int decimals) {
  final m = _amount.firstMatch(text.trim());
  if (m == null) return null;
  final whole = m.group(1)!;
  final frac = m.group(2) ?? '';
  if (whole.isEmpty && frac.isEmpty) return null;
  if (frac.length > decimals) return null;
  // More than 16 digits cannot be at or below the limit.
  if (whole.length + decimals > 16) return null;
  final f = frac.padRight(decimals, '0');
  final value =
      int.parse(whole.isEmpty ? '0' : whole) * _pow10(decimals) +
      (f.isEmpty ? 0 : int.parse(f));
  return value > maxAmountMinor ? null : value;
}

/// [minor] as money text for the user's locale.
String formatAmount(int minor, String currencyCode, {String? locale}) {
  if (minor.abs() > maxAmountMinor) {
    throw ArgumentError.value(minor, 'minor', 'beyond $maxAmountMinor');
  }
  final d = decimalsFor(currencyCode);
  return NumberFormat.simpleCurrency(
    locale: locale,
    name: currencyCode,
    decimalDigits: d,
  ).format(minor / _pow10(d));
}

/// Digits only, . as the separator: what an amount field is filled with.
String formatPlain(int minor, String currencyCode) {
  final d = decimalsFor(currencyCode);
  final sign = minor < 0 ? '-' : '';
  final a = minor.abs();
  if (d == 0) return '$sign$a';
  final p = _pow10(d);
  return '$sign${a ~/ p}.${(a % p).toString().padLeft(d, '0')}';
}

final _signed = RegExp(r'^([+-]?)(\d*)(?:\.(\d*))?$');

/// PocketMoney's signed decimal text as signed minor units. Digits beyond
/// [decimals] are rounded half up on the magnitude; rounded says whether any
/// of them was not zero. Null for anything that is not such a number, or a
/// magnitude above [maxAmountMinor]. Integer arithmetic only.
({int minor, bool rounded})? parseSignedDecimal(String text, int decimals) {
  final m = _signed.firstMatch(text.trim());
  if (m == null) return null;
  final whole = m.group(2)!;
  final frac = m.group(3) ?? '';
  if (whole.isEmpty && frac.isEmpty) return null;
  final kept = frac.length > decimals ? frac.substring(0, decimals) : frac;
  final extra = frac.length > decimals ? frac.substring(decimals) : '';
  final digits = '$whole${kept.padRight(decimals, '0')}'.replaceFirst(
    RegExp(r'^0+'),
    '',
  );
  // More than 16 digits cannot be at or below the limit.
  if (digits.length > 16) return null;
  var magnitude = digits.isEmpty ? 0 : int.parse(digits);
  if (extra.isNotEmpty && extra.codeUnitAt(0) >= 0x35) magnitude++;
  if (magnitude > maxAmountMinor) return null;
  final negative = m.group(1) == '-';
  return (
    minor: negative ? -magnitude : magnitude,
    rounded: extra.contains(RegExp('[1-9]')),
  );
}

/// What the user typed (digits and at most one . or ,) as it is shown while
/// typing: the whole part grouped in threes, the typed separator shown as the
/// locale's decimal sign, the digits after it unchanged.
String groupTyped(String typed, {String? locale}) {
  final symbols = NumberFormat.decimalPattern(locale).symbols;
  final at = typed.indexOf(RegExp('[.,]'));
  final whole = at < 0 ? typed : typed.substring(0, at);
  final grouped = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) grouped.write(symbols.GROUP_SEP);
    grouped.write(whole[i]);
  }
  if (at < 0) return grouped.toString();
  return '$grouped${symbols.DECIMAL_SEP}${typed.substring(at + 1)}';
}
