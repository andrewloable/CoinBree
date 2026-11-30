import 'dart:convert';

import 'package:drift/drift.dart';

import '../data/app_database.dart';
import '../security/log_cipher.dart';
import 'op.dart';

/// Moves saved changes from the outbox to this device's log: each outbox row
/// is encoded, sealed, appended, and only then deleted. A kill between the
/// append and the delete repeats the entry on the next run; applying an
/// operation twice changes nothing, so nothing is lost or doubled.
final class OutboxPump {
  OutboxPump({required this.db, required this.cipher, required this.append});

  final AppDatabase db;
  final LogCipher cipher;
  final Future<void> Function(Uint8List entry) append;

  Future<void> _tail = Future.value();

  /// Appends every outbox row, oldest first, and returns how many rows were
  /// appended. Runs one at a time: a call made during a run waits for it and
  /// then runs once more, so a row written in the meantime is not missed. A
  /// failed append stops the run and rethrows, keeping that row and the rest.
  Future<int> flush() {
    final run = _tail.then((_) => _run());
    _tail = run.then((_) {}, onError: (Object _) {});
    return run;
  }

  Future<int> _run() async {
    var appended = 0;
    while (true) {
      final row =
          await (db.select(db.outbox)
                ..orderBy([(o) => OrderingTerm(expression: o.seq)])
                ..limit(1))
              .getSingleOrNull();
      if (row == null) return appended;
      final ops = _decode(row.ops);
      // A row that holds no operation can only come from a bug: drop it so
      // it does not block the rows behind it.
      if (ops.isNotEmpty) {
        for (final chunk in chunkOps(ops)) {
          await append(cipher.seal(encodeEntry(chunk)));
        }
        appended++;
      }
      await (db.delete(db.outbox)..where((o) => o.seq.equals(row.seq))).go();
    }
  }

  static List<Op> _decode(String text) {
    try {
      final list = jsonDecode(text);
      if (list is! List) return const [];
      return [for (final j in list) ?Op.fromJson(j)];
    } on FormatException {
      return const [];
    }
  }
}
