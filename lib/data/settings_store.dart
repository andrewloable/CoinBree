import 'package:drift/drift.dart';

import 'app_database.dart';

enum AppTheme { system, light, dark }

/// Values that belong to this device only. Never synced: the setting table
/// is not one of the synced tables, and nothing here makes an operation.
final class SettingsStore {
  SettingsStore(this.db);

  final AppDatabase db;

  SimpleSelectStatement<Settings, SettingRow> _q(String key) =>
      db.select(db.settings)..where((t) => t.key.equals(key));

  Future<String?> get(String key) async =>
      (await _q(key).getSingleOrNull())?.value;

  /// Null deletes the row.
  Future<void> set(String key, String? value) async {
    if (value == null) {
      await (db.delete(db.settings)..where((t) => t.key.equals(key))).go();
    } else {
      await db
          .into(db.settings)
          .insertOnConflictUpdate(SettingRow(key: key, value: value));
    }
  }

  Stream<String?> watch(String key) =>
      _q(key).watchSingleOrNull().map((r) => r?.value);

  Stream<AppTheme> watchTheme() => watch('theme').map(
    (v) => AppTheme.values.firstWhere(
      (t) => t.name == v,
      orElse: () => AppTheme.system,
    ),
  );

  Future<void> setTheme(AppTheme theme) => set('theme', theme.name);

  /// Closing the window keeps a linked desktop running in the menu bar.
  Future<bool> keepRunning() async => await get('keep_running') != 'false';

  Future<void> setKeepRunning(bool value) =>
      set('keep_running', value ? 'true' : 'false');

  /// The note about keeping running was shown once.
  Future<bool> closeExplained() async => await get('close_explained') == 'true';

  Future<void> setCloseExplained() => set('close_explained', 'true');

  Future<String?> lastAccountId() => get('last_account');

  Future<void> setLastAccountId(String id) => set('last_account', id);
}
