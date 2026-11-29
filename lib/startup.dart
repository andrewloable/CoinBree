import 'package:flutter/foundation.dart';

import 'data/account_repository.dart';
import 'data/app_database.dart';
import 'data/category_repository.dart';
import 'data/database_opener.dart';
import 'data/name_suggestions.dart';
import 'data/row_store.dart';
import 'data/settings_store.dart';
import 'data/txn_queries.dart';
import 'data/txn_repository.dart';
import 'importing/import_copy.dart';
import 'importing/importer.dart';
import 'security/backup_exclusion.dart';
import 'security/secret_store.dart';
import 'sync/hlc.dart';

/// Everything the app's screens use, opened and ready.
final class AppServices {
  AppServices._(this.db, this.secrets, this.folder, this.clock, this.store)
    : settings = SettingsStore(db),
      accounts = AccountRepository(db, store),
      categories = CategoryRepository(db, store) {
    txns = TxnRepository(db, store, accounts);
    queries = TxnQueries(db);
    suggestions = NameSuggestions(db);
    importer = Importer(db, store);
  }

  final AppDatabase db;
  final SecretStore secrets;
  final String folder;
  final HlcClock clock;
  final RowStore store;
  final SettingsStore settings;
  final AccountRepository accounts;
  final CategoryRepository categories;
  late final TxnRepository txns;
  late final TxnQueries queries;
  late final NameSuggestions suggestions;
  late final Importer importer;

  Future<void> dispose() => db.close();
}

enum StartProblem { notEncrypted, keyMissing, keyWrong }

/// A start-up failure the screen can explain.
final class StartFailure implements Exception {
  const StartFailure(this.problem);
  final StartProblem problem;
}

typedef DatabaseOpener = Future<AppDatabase> Function({
  required SecretStore secrets,
  required String folder,
});

/// Opens the encrypted database, keeps the data folder out of iOS backups,
/// starts the clock above anything stored and builds the services.
Future<AppServices> startApp({
  required SecretStore secrets,
  required String folder,
  int Function()? nowMs,
  @visibleForTesting DatabaseOpener openDatabase = _open,
}) async {
  // A plain copy of a PocketMoney file left by an import that was stopped.
  await removeLeftoverImportCopy(folder);
  final AppDatabase db;
  try {
    db = await openDatabase(secrets: secrets, folder: folder);
  } on DatabaseNotEncrypted {
    throw const StartFailure(StartProblem.notEncrypted);
  } on DatabaseKeyMissing {
    throw const StartFailure(StartProblem.keyMissing);
  } on DatabaseKeyError {
    throw const StartFailure(StartProblem.keyWrong);
  }
  try {
    await excludeFromBackup(folder);
    final clock = HlcClock(
      nowMs: nowMs ?? () => DateTime.now().millisecondsSinceEpoch,
    );
    final store = RowStore(db, clock);
    await store.init();
    return AppServices._(db, secrets, folder, clock, store);
  } catch (_) {
    await db.close();
    rethrow;
  }
}

Future<AppDatabase> _open({
  required SecretStore secrets,
  required String folder,
}) => openAppDatabase(secrets: secrets, folder: folder);
