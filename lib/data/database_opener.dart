import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../security/secret_store.dart';
import 'app_database.dart';

/// A database file exists but its key is gone.
final class DatabaseKeyMissing implements Exception {
  const DatabaseKeyMissing();
}

final _hex64 = RegExp(r'^[0-9a-f]{64}$');

/// Opens `<folder>/coinbree.db` with the key from [secrets], making both on
/// first run. Never deletes or overwrites an existing database file.
Future<AppDatabase> openAppDatabase({
  required SecretStore secrets,
  required String folder,
  Random? random,
}) async {
  await Directory(folder).create(recursive: true);
  final path = '$folder/coinbree.db';
  final stored = await secrets.read(dbKeyName);
  final key = stored != null && _hex64.hasMatch(stored) ? stored : null;
  if (File(path).existsSync()) {
    if (key == null) throw const DatabaseKeyMissing();
    return AppDatabase.open(path: path, key: _bytes(key));
  }
  // On iOS keychain items can outlive an uninstalled app: a key without a
  // database is a leftover, and so is everything stored beside it.
  if (key != null) await secrets.deleteAll();
  final r = random ?? Random.secure();
  final fresh = Uint8List.fromList(List.generate(32, (_) => r.nextInt(256)));
  await secrets.write(
    dbKeyName,
    fresh.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
  );
  return AppDatabase.open(path: path, key: fresh);
}

Uint8List _bytes(String hex) => Uint8List.fromList([
  for (var i = 0; i < 64; i += 2) int.parse(hex.substring(i, i + 2), radix: 16),
]);
