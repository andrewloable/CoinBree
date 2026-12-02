import 'secret_store.dart';

/// A debug build started with invented demo data (COINBREE_DEMO) keeps it
/// apart from the library of whoever runs it: its own data folder (and so
/// its own single-instance lock) and its own key names. A release build
/// never does.
bool usesDemoStorage({required bool demo, required bool release}) =>
    demo && !release;

/// The data folder under [support]: coinbree, or coinbree-demo.
String appFolder(String support, {required bool demo}) =>
    '$support/${demo ? 'coinbree-demo' : 'coinbree'}';

/// [keychain] with every name prefixed, so a demo run never reads, writes or
/// deletes the real keys.
SecretStore demoSecretStore(SecretStore keychain) => _Prefixed(keychain);

final class _Prefixed implements SecretStore {
  _Prefixed(this._inner);

  final SecretStore _inner;
  static const _prefix = 'demo.';

  @override
  Future<String?> read(String key) => _inner.read('$_prefix$key');

  @override
  Future<void> write(String key, String value) =>
      _inner.write('$_prefix$key', value);

  @override
  Future<void> delete(String key) => _inner.delete('$_prefix$key');

  /// Only CoinBree's own names, prefixed: the keychain also holds the real
  /// keys (and on a Mac other apps' items).
  @override
  Future<void> deleteAll() async {
    for (final k in const [dbKeyName, syncKeyName, passwordHashName]) {
      await delete(k);
    }
  }
}
