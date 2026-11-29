import 'dart:math';
import 'dart:typed_data';

/// Crockford Base32: no I, L, O or U. A character's value is its index.
const crockfordAlphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

/// 5 bits per character, most significant bit first; the last character is
/// padded with zero bits.
String base32Encode(Uint8List bytes) {
  final out = StringBuffer();
  var buffer = 0;
  var bits = 0;
  for (final b in bytes) {
    buffer = (buffer << 8) | b;
    bits += 8;
    while (bits >= 5) {
      bits -= 5;
      out.write(crockfordAlphabet[(buffer >> bits) & 31]);
    }
    buffer &= (1 << bits) - 1;
  }
  if (bits > 0) out.write(crockfordAlphabet[(buffer << (5 - bits)) & 31]);
  return out.toString();
}

/// The reverse of [base32Encode]. Does no normalising.
Uint8List base32Decode(String chars, int byteLength) {
  if (chars.length != (byteLength * 8 + 4) ~/ 5) {
    throw const FormatException('wrong number of characters');
  }
  final out = Uint8List(byteLength);
  var buffer = 0;
  var bits = 0;
  var n = 0;
  for (var i = 0; i < chars.length; i++) {
    final v = crockfordAlphabet.indexOf(chars[i]);
    if (v < 0) throw const FormatException('character not in the alphabet');
    buffer = (buffer << 5) | v;
    bits += 5;
    if (bits >= 8) {
      bits -= 8;
      out[n++] = (buffer >> bits) & 0xff;
      buffer &= (1 << bits) - 1;
    }
  }
  if (buffer != 0) throw const FormatException('padding bits are not zero');
  return out;
}

int _check(String key26) {
  var sum = 0;
  for (var i = 0; i < key26.length; i++) {
    sum += (i + 1) * crockfordAlphabet.indexOf(key26[i]);
  }
  return sum % 1021;
}

/// The secret every device of one user holds. 16 bytes.
final class SyncKey {
  SyncKey(Uint8List bytes) : bytes = Uint8List.fromList(bytes) {
    if (bytes.length != 16) {
      throw ArgumentError('a sync key is 16 bytes');
    }
  }

  factory SyncKey.generate([Random? random]) {
    final r = random ?? Random.secure();
    return SyncKey(
      Uint8List.fromList(List.generate(16, (_) => r.nextInt(256))),
    );
  }

  /// Accepts the text form typed by a person. Messages never contain the input.
  factory SyncKey.parse(String text) {
    final s = text
        .toUpperCase()
        .replaceAll(RegExp(r'[\s-]'), '')
        .replaceAll(RegExp('[IL]'), '1')
        .replaceAll('O', '0');
    if (s.length != 28) {
      throw const FormatException('a sync key has 28 characters');
    }
    final key = s.substring(0, 26);
    final bytes = base32Decode(key, 16);
    final hi = crockfordAlphabet.indexOf(s[26]);
    final lo = crockfordAlphabet.indexOf(s[27]);
    if (hi < 0 || lo < 0 || (hi << 5 | lo) != _check(key)) {
      throw const FormatException('the sync key check characters do not match');
    }
    return SyncKey(bytes);
  }

  final Uint8List bytes;

  /// 28 characters: 26 for the key, 2 check characters.
  String get compact {
    final key = base32Encode(bytes);
    final c = _check(key);
    return '$key${crockfordAlphabet[c >> 5]}${crockfordAlphabet[c & 31]}';
  }

  /// [compact] in 7 groups of 4 joined by -.
  String get text {
    final c = compact;
    return [for (var i = 0; i < 28; i += 4) c.substring(i, i + 4)].join('-');
  }

  @override
  bool operator ==(Object other) {
    if (other is! SyncKey) return false;
    for (var i = 0; i < 16; i++) {
      if (bytes[i] != other.bytes[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(bytes);

  @override
  String toString() => 'SyncKey(hidden)';
}
