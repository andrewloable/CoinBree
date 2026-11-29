import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_pear/flutter_pear.dart';

import '../sync/key_derivation.dart';
import '../sync/p2p_port.dart';
import '../sync/peer_channel.dart';
import '../sync/sync_key.dart';

/// One log per device, copied both ways and passed on. Plain-text entries.
class SpikeLogs {
  SpikeLogs(
    this._port,
    this._key,
    this._file,
    this._log, {
    this.readOthers = true,
  });

  final bool readOthers;

  final P2pPort _port;
  final SyncKey _key;
  final File _file;
  final void Function(String) _log;

  late final PearCore own;
  late final String _logName = deriveLogName(_key.bytes);
  final known = <String>{};
  final cursors = <String, int>{};
  final cores = <String, PearCore>{};
  final _channels = <PeerChannel>[];
  final _replicated = <String>{};
  final _busy = <String>{};
  final _opened = <String>{};

  /// Logs whose normal reader waits while a timed read runs.
  final paused = <String>{};
  var _written = 0;

  static String short(String hex) => hex.substring(0, 8);

  Future<void> open() async {
    own = await _port.openLog(name: _logName);
    _load();
    cores[own.key.hex] = own;
    known.add(own.key.hex);
    _log('own log ${short(own.key.hex)}, length ${own.length}');
    for (final hex in known.toList()) {
      await _openKnown(hex);
    }
    _save();
  }

  void _load() {
    try {
      final j = jsonDecode(_file.readAsStringSync()) as Map<String, Object?>;
      if (j['logName'] != _logName) return; // another sync key's state
      known.addAll((j['keys'] as List).cast<String>());
      (j['cursors'] as Map).forEach((k, v) => cursors[k as String] = v as int);
      _log('restored ${known.length} known logs');
    } on FileSystemException {
      // First start.
    }
  }

  void _save() {
    _file.parent.createSync(recursive: true);
    _file.writeAsStringSync(
      jsonEncode({
        'logName': _logName,
        'keys': known.toList(),
        'cursors': cursors,
      }),
    );
  }

  Future<void> _openKnown(String hex) async {
    if (!_opened.add(hex)) return;
    final core = cores[hex] ??= await _port.openLog(key: PearKey.fromHex(hex));
    core.updates.listen((_) => _pump(hex));
    for (final c in _channels) {
      await _replicate(core, c);
    }
    _pump(hex);
  }

  Future<void> _replicate(PearCore core, PeerChannel c) async {
    if (!_replicated.add('${core.key.hex}|${c.remotePublicKey.hex}')) return;
    try {
      await core.replicate(c.connection);
    } catch (e) {
      _log('replicate ${short(core.key.hex)} failed: $e');
    }
  }

  /// After an accepted handshake: trade key lists, replicate everything.
  Future<void> addChannel(PeerChannel c) async {
    _channels.add(c);
    await c.send({'t': 'logs', 'keys': known.toList()});
    for (final core in cores.values.toList()) {
      await _replicate(core, c);
    }
    try {
      while (true) {
        final m = await c.next();
        if (m['t'] == 'logs' && m['keys'] is List) {
          await _learn((m['keys'] as List).whereType<String>());
        }
      }
    } on ChannelClosed {
      _channels.remove(c);
      _replicated.removeWhere((r) => r.endsWith(c.remotePublicKey.hex));
      _log('channel to ${short(c.remotePublicKey.hex)} closed');
    }
  }

  Future<void> _learn(Iterable<String> keys) async {
    final fresh = keys
        .where((k) => RegExp(r'^[0-9a-f]{64}$').hasMatch(k))
        .where(known.add)
        .toList();
    if (fresh.isEmpty) return;
    _log('learned ${fresh.map(short).join(', ')}');
    _save();
    for (final hex in fresh) {
      await _openKnown(hex);
    }
    for (final c in _channels.toList()) {
      await c.send({'t': 'logs', 'keys': known.toList()});
    }
  }

  /// Reads every entry past the cursor; a failed read waits 15 s and never
  /// holds up the other logs.
  Future<void> _pump(String hex) async {
    final core = cores[hex];
    if (core == null || paused.contains(hex) || !_busy.add(hex)) return;
    if (!readOthers && core != own) {
      _busy.remove(hex);
      return;
    }
    try {
      while ((cursors[hex] ?? 0) < core.length) {
        final i = cursors[hex] ?? 0;
        try {
          final data = await core.get(i).timeout(const Duration(seconds: 10));
          final text = utf8.decode(data, allowMalformed: true);
          final shown = text.length > 80
              ? '${text.substring(0, 80)}... (${data.length} bytes)'
              : text;
          _log('${short(hex)} #$i: $shown');
          cursors[hex] = i + 1;
          _save();
        } catch (_) {
          _log('${short(hex)} #$i: not available yet');
          Timer(const Duration(seconds: 15), () => _pump(hex));
          return;
        }
      }
    } finally {
      _busy.remove(hex);
    }
  }

  Future<void> writeEntry(String deviceName) async {
    _written++;
    final text = '$deviceName $_written ${DateTime.now().toIso8601String()}';
    await own.append([Uint8List.fromList(utf8.encode(text))]);
  }
}
