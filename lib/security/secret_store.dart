/// The platform's secure storage, behind an interface so tests can use a map.
abstract interface class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
  Future<void> deleteAll();
}

const dbKeyName = 'db_key';
const syncKeyName = 'sync_key';
const passwordHashName = 'local_password_hash';
