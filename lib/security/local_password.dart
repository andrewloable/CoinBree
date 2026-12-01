import 'package:sodium/sodium_sumo.dart';

import 'secret_store.dart';

/// CoinBree's own password, for a device with no device unlock. Only an
/// Argon2id hash (with its own random salt) is kept, in secure storage; the
/// password is never stored, synced, logged or recoverable.
final class LocalPassword {
  LocalPassword(this.secrets, this.sodium);

  final SecretStore secrets;
  final SodiumSumo sodium;

  static String? problem(String password) {
    if (password.length < 6) return 'Use at least 6 characters.';
    if (password.length > 128) return 'Use at most 128 characters.';
    return null;
  }

  Future<bool> isSet() async => await secrets.read(passwordHashName) != null;

  Future<void> set(String password) async {
    final p = problem(password);
    if (p != null) throw ArgumentError(p);
    final pwhash = sodium.crypto.pwhash;
    await secrets.write(
      passwordHashName,
      pwhash.str(
        password: password,
        opsLimit: pwhash.opsLimitInteractive,
        memLimit: pwhash.memLimitInteractive,
      ),
    );
  }

  /// False when no password is set or the stored value is not a hash.
  /// Never throws.
  Future<bool> verify(String password) async {
    final hash = await secrets.read(passwordHashName);
    if (hash == null) return false;
    try {
      return sodium.crypto.pwhash.strVerify(
        passwordHash: hash,
        password: password,
      );
    } on Object {
      return false;
    }
  }

  Future<void> clear() => secrets.delete(passwordHashName);
}
