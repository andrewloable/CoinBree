import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_pear/flutter_pear.dart';

import 'spike_logs.dart';

/// Bulk writes and a timed parallel read. All data is invented.
class SpikeBench {
  SpikeBench(this._logs, this._log);

  final SpikeLogs _logs;
  final void Function(String) _log;
  final _rand = Random(42);
  var _n = 0;
  String progress = '';

  String _hex(int bytes) => List.generate(
    bytes,
    (_) => _rand.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  String _word(int length) => String.fromCharCodes(
    List.generate(length, (_) => 97 + _rand.nextInt(26)),
  );

  Map<String, Object?> _op() => {
    'table': 'txn',
    'id': _hex(16),
    'hlc': 1795852800000000 + (_n++) * 1000,
    'by': _hex(32),
    'row': {
      'kind': 'expense',
      'amount_minor': _rand.nextInt(1000000),
      'name': _word(12),
      'account_id': _hex(16),
      'category_id': _hex(16),
      'date': '2026-11-${(1 + _rand.nextInt(28)).toString().padLeft(2, '0')}',
    },
  };

  Uint8List _entry(int ops) => Uint8List.fromList(
    utf8.encode(jsonEncode({'v': 1, 'ops': List.generate(ops, (_) => _op())})),
  );

  Future<void> writeBatches() async {
    final w = Stopwatch()..start();
    try {
      for (var i = 0; i < 40; i++) {
        final e = _entry(500);
        if (i == 0) _log('one entry of 500 operations is ${e.length} bytes');
        await _logs.own.append([e]);
      }
      _log(
        'wrote 40 x 500 in ${w.elapsedMilliseconds} ms, '
        'own log length ${_logs.own.length}',
      );
    } catch (e) {
      _log('write 40 x 500 failed: $e');
    }
  }

  Future<void> writeSingles() async {
    final w = Stopwatch()..start();
    try {
      for (var i = 0; i < 50; i++) {
        await _logs.own.append(List.generate(100, (_) => _entry(1)));
      }
      _log(
        'wrote 5,000 singles in ${w.elapsedMilliseconds} ms, '
        'own log length ${_logs.own.length}',
      );
    } catch (e) {
      _log('write 5,000 singles failed: $e');
    }
  }

  /// Reads [core] from entry 0 to its length with [window] reads in flight.
  Future<void> timedRead(String hex, PearCore core, int window) async {
    _logs.paused.add(hex);
    final total = core.length;
    var next = 0;
    var done = 0;
    var failed = 0;
    var bytes = 0;
    final w = Stopwatch()..start();
    final ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      progress = 'Receiving $done of $total';
      _log(progress);
    });
    Future<void> worker() async {
      while (next < total) {
        final i = next++;
        for (var attempt = 1; ; attempt++) {
          try {
            final data = await core.get(i).timeout(const Duration(seconds: 30));
            bytes += data.length;
            done++;
            break;
          } catch (_) {
            if (attempt == 4) {
              failed++;
              break;
            }
          }
        }
      }
    }

    try {
      await Future.wait(List.generate(window, (_) => worker()));
    } finally {
      ticker.cancel();
      _logs.paused.remove(hex);
    }
    final secs = w.elapsedMilliseconds / 1000;
    progress = '';
    _log(
      'timed read ${SpikeLogs.short(hex)}: $done entries read, '
      '$failed failed, $bytes bytes, ${secs.toStringAsFixed(1)} s, '
      '${(done / secs).toStringAsFixed(1)} entries/s, window $window',
    );
  }
}
