import 'app_database.dart';
import 'backup_file.dart';
import 'settings_store.dart';

const _day = 86400000;

/// Whether Home should say "Back up your data": there is at least one
/// transaction, the reminder is not snoozed, and either no backup was ever
/// made and the oldest transaction is more than 14 days old, or the last
/// backup is more than 30 days old and something changed since.
/// [latestChangeHlc] is the highest hlc of the data tables (milliseconds
/// times 1,000).
bool shouldRemind({
  required int nowMs,
  required int? lastBackupMs,
  required int? snoozedUntilMs,
  required int? oldestTxnMs,
  required int latestChangeHlc,
}) {
  if (oldestTxnMs == null) return false;
  if (snoozedUntilMs != null && nowMs < snoozedUntilMs) return false;
  if (lastBackupMs == null) return nowMs - oldestTxnMs > 14 * _day;
  return nowMs - lastBackupMs > 30 * _day &&
      latestChangeHlc > lastBackupMs * 1000;
}

/// The reminder's state, kept in this device's own settings and never
/// synced.
final class BackupReminder {
  BackupReminder(this.db, this.settings, {required this.nowMs});

  final AppDatabase db;
  final SettingsStore settings;
  final int Function() nowMs;

  Future<int?> _int(String key) async =>
      int.tryParse(await settings.get(key) ?? '');

  Future<bool> due() async {
    // Every table the backup file holds counts as data.
    final latest = [
      for (final t in backupTables) 'SELECT max(hlc) AS m FROM $t',
    ].join(' UNION ALL ');
    final r = await db
        .customSelect(
          'SELECT (SELECT min(created_at) FROM txn WHERE deleted = 0) AS '
          'oldest, (SELECT max(m) FROM ($latest)) AS latest',
        )
        .getSingle();
    return shouldRemind(
      nowMs: nowMs(),
      lastBackupMs: await _int('last_backup_at'),
      snoozedUntilMs: await _int('backup_snoozed_until'),
      oldestTxnMs: r.read<int?>('oldest'),
      latestChangeHlc: r.read<int?>('latest') ?? 0,
    );
  }

  Future<void> recordBackup() => settings.set('last_backup_at', '${nowMs()}');

  /// Later: hidden for 7 days.
  Future<void> snooze() =>
      settings.set('backup_snoozed_until', '${nowMs() + 7 * _day}');
}
