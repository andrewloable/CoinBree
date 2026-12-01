import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'secret_store.dart';

/// Keys in one JSON file readable only by the user, for a Linux desktop with
/// no secret service. Every write goes to a fresh file made 0600 before any
/// secret is in it, then renamed over the old one. A damaged file is an
/// error and is never overwritten.
final class FileSecretStore implements SecretStore {
  FileSecretStore(
    this.path, {
    @visibleForTesting this.beforeSecretWritten,
    @visibleForTesting this.chmod = 'chmod',
  });

  final String path;

  /// Called with the temporary file once its mode is set, while it is empty.
  final void Function(String tempPath)? beforeSecretWritten;

  /// The command that sets the file's mode.
  final String chmod;

  Future<Map<String, String>> _load() async {
    final f = File(path);
    if (!f.existsSync()) return {};
    try {
      final json = jsonDecode(await f.readAsString());
      if (json is Map) return json.cast<String, String>();
    } on FormatException {
      // Reported below.
    }
    throw StateError('key file is damaged');
  }

  Future<void> _save(Map<String, String> values) async {
    final temp = File('$path.tmp');
    await temp.parent.create(recursive: true);
    await temp.writeAsString('', flush: true);
    if (!Platform.isWindows) {
      final r = await Process.run(chmod, ['600', temp.path]);
      if (r.exitCode != 0) {
        await temp.delete();
        throw StateError('could not make the key file private');
      }
    }
    beforeSecretWritten?.call(temp.path);
    await temp.writeAsString(jsonEncode(values), flush: true);
    await temp.rename(path);
  }

  @override
  Future<String?> read(String key) async => (await _load())[key];

  @override
  Future<void> write(String key, String value) async =>
      _save({...await _load(), key: value});

  @override
  Future<void> delete(String key) async =>
      _save({...await _load()}..remove(key));

  @override
  Future<void> deleteAll() async {
    await _load();
    await _save({});
  }
}
