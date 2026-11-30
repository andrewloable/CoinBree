import 'dart:math';

import '../security/secret_store.dart';
import 'sync_key.dart';

/// The one place that reads and writes the sync key. It lives only in secure
/// storage: never in the database, a log or an export.
final class SyncKeyStore {
  SyncKeyStore(this.secrets, {this.random});

  final SecretStore secrets;
  final Random? random;

  /// The stored key, or null when there is none or it does not parse.
  Future<SyncKey?> read() async {
    final text = await secrets.read(syncKeyName);
    if (text == null) return null;
    try {
      return SyncKey.parse(text);
    } on FormatException {
      return null;
    }
  }

  /// Makes and stores a new key. Never replaces one silently: a replaced key
  /// cuts this device off from its other devices.
  Future<SyncKey> create() async {
    if (await secrets.read(syncKeyName) != null) {
      throw StateError('a sync key is already stored');
    }
    final key = SyncKey.generate(random);
    await secrets.write(syncKeyName, key.compact);
    return key;
  }

  /// Stores [key] over whatever is there (a device being linked).
  Future<void> replace(SyncKey key) => secrets.write(syncKeyName, key.compact);

  Future<void> clear() => secrets.delete(syncKeyName);
}
