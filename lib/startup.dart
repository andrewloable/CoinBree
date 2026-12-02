import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'data/account_repository.dart';
import 'data/backup_reminder.dart';
import 'data/backup_restore.dart';
import 'data/app_database.dart';
import 'data/category_fill.dart';
import 'data/category_repository.dart';
import 'data/currency_repository.dart';
import 'data/database_opener.dart';
import 'data/name_suggestions.dart';
import 'data/reports.dart';
import 'data/row_store.dart';
import 'data/settings_store.dart';
import 'data/temp_file.dart';
import 'data/txn_queries.dart';
import 'data/txn_repository.dart';
import 'importing/import_copy.dart';
import 'importing/importer.dart';
import 'security/attempt_limiter.dart';
import 'security/demo_storage.dart';
import 'security/backup_exclusion.dart';
import 'security/device_auth.dart';
import 'security/local_password.dart';
import 'security/lock_controller.dart';
import 'security/secret_store.dart';
import 'security/secret_store_choice.dart';
import 'security/secure_secret_store.dart';
import 'security/sodium_loader.dart';
import 'sync/device_registry.dart';
import 'sync/hlc.dart';
import 'sync/p2p_port.dart';
import 'sync/pear_start.dart';
import 'sync/single_instance.dart';
import 'sync/sync_engine.dart';
import 'sync/sync_key_store.dart';

/// Everything the app's screens use, opened and ready.
final class AppServices {
  AppServices._(
    this.db,
    this.secrets,
    this.folder,
    this.clock,
    this.store,
    this.syncKeys,
    this.engine,
    this.portFactory,
    this.lock,
    this.nowMs,
    this.secretsInFile,
  ) : settings = SettingsStore(db),
      devices = DeviceRegistry(db, store),
      accounts = AccountRepository(db, store),
      categories = CategoryRepository(db, store) {
    txns = TxnRepository(db, store, accounts);
    restore = BackupRestore(store);
    currencies = CurrencyRepository(db, store, accounts);
    reports = Reports(db);
    queries = TxnQueries(db);
    suggestions = NameSuggestions(db);
    categoryFill = CategoryFill(db, txns);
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

  /// Fills blank categories from names: at start, and from Categories
  /// after a preview.
  late final CategoryFill categoryFill;
  late final Importer importer;
  final SyncKeyStore syncKeys;
  final DeviceRegistry devices;
  final SyncEngine engine;
  final LockController lock;
  late final BackupRestore restore;
  late final CurrencyRepository currencies;
  late final Reports reports;
  late final BackupReminder reminder = BackupReminder(
    db,
    settings,
    nowMs: nowMs,
  );

  /// Wall time in milliseconds: the real clock, or a test's.
  final int Function() nowMs;

  /// The keys sit in a file beside the data (a Linux desktop with no
  /// secret service).
  final bool secretsInFile;

  /// Starts the P2P runtime: also used to show a link code before the device
  /// has a key.
  final Future<P2pPort> Function() portFactory;

  Future<void> dispose() async {
    await engine.stop();
    await db.close();
  }
}

/// Whether this copy of the app may run. [lock] is held for the life of the
/// process on a desktop; the OS frees it when the process ends.
final class InstanceClaim {
  const InstanceClaim._(this.granted, this.lock);
  final bool granted;
  final RandomAccessFile? lock;
}

const _desktops = {
  TargetPlatform.macOS,
  TargetPlatform.windows,
  TargetPlatform.linux,
};

/// Two copies cannot open the same P2P storage, so on a desktop the app
/// takes an exclusive lock in its data folder before opening anything. A
/// phone's system already runs one copy, so there it takes no lock.
Future<InstanceClaim> claimDesktopInstance({
  required String folder,
  TargetPlatform? platform,
}) async {
  if (!_desktops.contains(platform ?? defaultTargetPlatform)) {
    return const InstanceClaim._(true, null);
  }
  final lock = await claimSingleInstance('$folder/instance.lock');
  return InstanceClaim._(lock != null, lock);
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
  @visibleForTesting Future<P2pPort> Function() portFactory = startPear,
  DeviceAuth? auth,
  bool secretsInFile = false,
}) async {
  // Plain copies left by an import or a share that was stopped.
  await removeLeftoverImportCopy(folder);
  await removeLeftoverExports(folder);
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
    final now = nowMs ?? () => DateTime.now().millisecondsSinceEpoch;
    final clock = HlcClock(nowMs: now);
    final store = RowStore(db, clock);
    await store.init();
    // A linked device keeps its ID, so a save made before sync has started
    // still goes to the outbox.
    if (await secrets.read(syncKeyName) != null) {
      store.deviceId = await SettingsStore(db).get(ownDeviceIdSetting);
    }
    final syncKeys = SyncKeyStore(secrets);
    final engine = SyncEngine(
      db: db,
      store: store,
      clock: clock,
      keys: syncKeys,
      portFactory: portFactory,
      sodium: loadSodium,
      deviceName: defaultDeviceName(Platform.operatingSystem),
      platform: Platform.operatingSystem,
      nowMs: now,
    );
    // A failed flush leaves the row in the outbox for the next one.
    store.onPublished = () =>
        unawaited(engine.flush().catchError((Object _) {}));
    final settings = SettingsStore(db);
    final lock = LockController(
      settings: settings,
      auth: auth ?? LocalAuthDeviceAuth(),
      password: LocalPassword(secrets, await loadSodium()),
      limiter: AttemptLimiter(settings, nowMs: now),
      nowMs: now,
    );
    await lock.init();
    // Never awaited: the first screen does not wait for the network, and a
    // device with no key starts nothing.
    unawaited(engine.start().catchError((Object _) {}));
    final services = AppServices._(
      db,
      secrets,
      folder,
      clock,
      store,
      syncKeys,
      engine,
      portFactory,
      lock,
      now,
      secretsInFile,
    );
    // Old transactions with no category get their name's usual one. A
    // convenience: if it fails, the app still starts.
    await services.categoryFill.fillAll().catchError((Object _) => 0);
    return services;
  } catch (_) {
    await db.close();
    rethrow;
  }
}

Future<AppDatabase> _open({
  required SecretStore secrets,
  required String folder,
}) => openAppDatabase(secrets: secrets, folder: folder);

/// The platform's secure storage, or on a Linux desktop without a working
/// secret service a private file in [folder] (see chooseSecretStore). A
/// [demo] run uses its own key names (lib/security/demo_storage.dart).
Future<SecretStoreChoice> chooseAppSecretStore(
  String folder, {
  bool demo = false,
}) => chooseSecretStore(
  folder: folder,
  secure: demo ? demoSecretStore(SecureSecretStore()) : appSecretStore(),
);
