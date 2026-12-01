import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'migrating_secret_store.dart';
import 'secret_store.dart';

/// CoinBree's own keychain service on a Mac, apart from other apps.
const _macServiceName = 'tech.loable.coinbree';

/// The app's secret store: CoinBree's own service, taking over its keys from
/// the shared service that earlier builds used.
SecretStore appSecretStore() => MigratingSecretStore(
  SecureSecretStore(),
  SecureSecretStore.legacy(),
  keys: {dbKeyName, syncKeyName, passwordHashName},
);

/// [SecretStore] over the platform's secure storage. Items stay on this
/// device: never in a device backup or a keychain sync.
final class SecureSecretStore implements SecretStore {
  SecureSecretStore() : this._(_macServiceName);

  /// The store earlier builds wrote to on a Mac: flutter_secure_storage's
  /// default service, shared by every app that uses its defaults.
  SecureSecretStore.legacy() : this._(AppleOptions.defaultAccountName);

  SecureSecretStore._(String macService)
    : _storage = FlutterSecureStorage(
        iOptions: IOSOptions(
          accessibility: KeychainAccessibility.first_unlock_this_device,
          synchronizable: false,
        ),
        // The login keychain: the data protection keychain needs a signing
        // team in every build (docs/03-roadmap.md, Decisions).
        mOptions: MacOsOptions(
          accountName: macService,
          accessibility: KeychainAccessibility.first_unlock_this_device,
          synchronizable: false,
          usesDataProtectionKeychain: false,
        ),
      );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);

  @override
  Future<void> deleteAll() => _storage.deleteAll();
}
