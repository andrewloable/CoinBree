import 'dart:io';

import 'package:flutter/foundation.dart';

import 'file_secret_store.dart';
import 'secret_store.dart';

final class SecretStoreChoice {
  const SecretStoreChoice(this.store, {required this.inFile});
  final SecretStore store;

  /// The keys sit in a file beside the data (a Linux desktop with no secret
  /// service): Settings says so.
  final bool inFile;
}

const _probe = 'coinbree_probe';

/// The secure store everywhere but on a Linux desktop without a working
/// secret service. Once the key file exists it is always used, so the keys
/// can never be split between two places.
Future<SecretStoreChoice> chooseSecretStore({
  required String folder,
  required SecretStore secure,
  TargetPlatform? platform,
}) async {
  if ((platform ?? defaultTargetPlatform) != TargetPlatform.linux) {
    return SecretStoreChoice(secure, inFile: false);
  }
  final file = FileSecretStore('$folder/keys.json');
  if (await _exists(file.path)) return SecretStoreChoice(file, inFile: true);
  try {
    await secure.write(_probe, 'ok');
    final back = await secure.read(_probe);
    await secure.delete(_probe);
    if (back == 'ok') return SecretStoreChoice(secure, inFile: false);
  } on Object {
    // No secret service: the file below.
  }
  return SecretStoreChoice(file, inFile: true);
}

Future<bool> _exists(String path) => File(path).exists();
