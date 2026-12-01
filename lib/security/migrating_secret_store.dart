import 'secret_store.dart';

/// [own] in front of a [legacy] store that earlier builds wrote to: a key of
/// CoinBree's ([keys]) found only in [legacy] is moved to [own] when read.
/// Nothing else in [legacy] is ever read or deleted, because on a Mac the
/// legacy keychain service is shared with other apps.
final class MigratingSecretStore implements SecretStore {
  MigratingSecretStore(this.own, this.legacy, {required this.keys});

  final SecretStore own;
  final SecretStore legacy;
  final Set<String> keys;

  @override
  Future<String?> read(String key) async {
    final value = await own.read(key);
    if (value != null || !keys.contains(key)) return value;
    final old = await legacy.read(key);
    if (old != null) {
      await own.write(key, old);
      await legacy.delete(key);
    }
    return old;
  }

  @override
  Future<void> write(String key, String value) => own.write(key, value);

  @override
  Future<void> delete(String key) async {
    await own.delete(key);
    if (keys.contains(key)) await legacy.delete(key);
  }

  @override
  Future<void> deleteAll() async {
    await own.deleteAll();
    for (final k in keys) {
      await legacy.delete(k);
    }
  }
}
