import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'tables.dart';

export 'tables.dart';

part 'app_database.g.dart';

/// The bundled SQLite has no encryption.
final class DatabaseNotEncrypted implements Exception {
  const DatabaseNotEncrypted();
}

/// The key does not open this file.
final class DatabaseKeyError implements Exception {
  const DatabaseKeyError();
}

@DriftDatabase(
  tables: [
    Accounts,
    Categories,
    Txn,
    Devices,
    SyncCursors,
    Outbox,
    Settings,
    Currencies,
  ],
)
class AppDatabase extends _$AppDatabase {
  @visibleForTesting
  AppDatabase.forTesting(super.e);

  AppDatabase._(super.e);

  /// Opens or creates the encrypted file at [path] with the raw 32-byte
  /// [key]. Refuses a build whose SQLite has no cipher, and never falls back
  /// to an unencrypted file.
  static Future<AppDatabase> open({
    required String path,
    required Uint8List key,
    @visibleForTesting String cipherQuery = 'PRAGMA cipher',
    @visibleForTesting String keyPragma = 'key',
  }) async {
    if (key.length != 32) {
      throw ArgumentError('the database key is 32 bytes');
    }
    final file = File(path);
    final existed = file.existsSync();
    final hex = key.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final db = AppDatabase._(
      NativeDatabase(
        file,
        setup: (raw) {
          // No answer, or an error, means the cipher cannot be confirmed.
          bool hasCipher;
          try {
            hasCipher = raw.select(cipherQuery).isNotEmpty;
          } on SqliteException {
            hasCipher = false;
          }
          if (!hasCipher) throw const DatabaseNotEncrypted();
          // An SqliteException names its statement, which here holds the
          // key, so none may leave this function.
          try {
            raw.execute("PRAGMA cipher = 'sqlcipher'");
            raw.execute('PRAGMA legacy = 4');
            raw.execute('PRAGMA $keyPragma = "x\'$hex\'"');
            raw.select('SELECT count(*) FROM sqlite_master');
          } on SqliteException {
            throw const DatabaseKeyError();
          }
        },
      ),
    );
    try {
      await db.customSelect('SELECT 1').get();
      return db;
    } on DatabaseNotEncrypted {
      await db.close();
      if (!existed && file.existsSync()) file.deleteSync();
      rethrow;
    } catch (_) {
      await db.close();
      rethrow;
    }
  }

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      // Version 2 (CoinBree version 1) adds the synced currency table.
      if (from < 2) await m.createTable(currencies);
    },
  );
}
