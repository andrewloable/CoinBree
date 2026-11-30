import 'dart:typed_data';

import '../data/app_database.dart';
import '../data/row_store.dart';
import '../data/settings_store.dart';
import '../security/log_cipher.dart';
import 'hlc.dart';
import 'op.dart';

/// The two things the reader needs from a log.
abstract interface class LogSource {
  int get length;
  Future<Uint8List> get(int index);
}

/// Reads in flight at once: the window chosen in Phase 0
/// (docs/phase0-results.md, First sync speed).
const logReadWindow = 64;

const undecryptableSetting = 'sync_undecryptable';

final class ReadOutcome {
  const ReadOutcome({
    required this.applied,
    required this.length,
    this.undecryptable = 0,
    this.unavailable = false,
    this.updateNeeded = false,
    this.clockWarning = false,
  });

  /// The cursor after the call.
  final int applied;
  final int length;
  final int undecryptable;

  /// An entry no connected peer could give: the log stopped there.
  final bool unavailable;

  /// An entry written by a newer app version: the log stopped before it.
  final bool updateNeeded;

  /// An operation's hlc is more than a day ahead of this device's clock.
  final bool clockWarning;
}

/// Fetches, decrypts and applies another device's log, a window of entries
/// at a time, moving the cursor in the same transaction as the rows.
final class LogReader {
  LogReader({
    required this.db,
    required this.store,
    required this.cipher,
    required this.clock,
    this.window = logReadWindow,
    this.readTimeout = const Duration(seconds: 30),
  });

  final AppDatabase db;
  final RowStore store;
  final LogCipher cipher;
  final HlcClock clock;
  final int window;
  final Duration readTimeout;

  Future<int> _cursor(String deviceId) async =>
      (await (db.select(
            db.syncCursors,
          )..where((c) => c.deviceId.equals(deviceId))).getSingleOrNull())
          ?.applied ??
      0;

  Future<ReadOutcome> catchUp(
    String deviceId,
    LogSource log, {
    void Function(int applied, int length)? onProgress,
  }) async {
    var cursor = await _cursor(deviceId);
    var undecryptable = 0;
    var unavailable = false, updateNeeded = false, clockWarning = false;
    while (cursor < log.length && !unavailable && !updateNeeded) {
      final end = cursor + window < log.length ? cursor + window : log.length;
      final reads = [
        for (var i = cursor; i < end; i++) log.get(i).timeout(readTimeout),
      ];
      final ops = <Op>[];
      var next = cursor, skipped = 0;
      for (final read in reads) {
        final Uint8List sealed;
        try {
          sealed = await read;
        } on Object {
          unavailable = true;
          break;
        }
        final plain = cipher.open(sealed);
        if (plain == null) {
          skipped++;
          next++;
          continue;
        }
        final decoded = decodeEntry(plain);
        if (decoded.newerVersion) {
          updateNeeded = true;
          break;
        }
        for (final op in decoded.ops) {
          if (clock.isFarAhead(op.hlc)) clockWarning = true;
        }
        ops.addAll(decoded.ops);
        next++;
      }
      // Reads past the stop point finish (or time out) on their own.
      for (final read in reads) {
        read.ignore();
      }
      if (next > cursor) {
        await db.transaction(() async {
          await store.applyRemote(deviceId: deviceId, applied: next, ops: ops);
          if (skipped > 0) await _addUndecryptable(skipped);
        });
      }
      undecryptable += skipped;
      cursor = next;
      onProgress?.call(cursor, log.length);
    }
    return ReadOutcome(
      applied: cursor,
      length: log.length,
      undecryptable: undecryptable,
      unavailable: unavailable,
      updateNeeded: updateNeeded,
      clockWarning: clockWarning,
    );
  }

  Future<void> _addUndecryptable(int n) async {
    final settings = SettingsStore(db);
    final had = int.tryParse(await settings.get(undecryptableSetting) ?? '');
    await settings.set(undecryptableSetting, '${(had ?? 0) + n}');
  }
}
