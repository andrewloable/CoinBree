import 'dart:io';

import '../startup.dart';

Future<void> _delete(File f) => f.delete();

/// Erases CoinBree on this device: its database, its keys and its lock, for
/// a forgotten local password; the data returns by linking again. Other
/// devices are not touched, and neither is flutter_pear's own folder (shared
/// on a Mac, and holding only log entries sealed with a key erased here).
/// Every step is tried; the first error is rethrown at the end.
Future<void> eraseThisDevice(
  AppServices services, {
  Future<void> Function(File) deleteFile = _delete,
}) async {
  Object? first;
  StackTrace? firstTrace;
  Future<void> attempt(Future<void> Function() step) async {
    try {
      await step();
    } on Object catch (e, t) {
      first ??= e;
      firstTrace ??= t;
    }
  }

  await attempt(services.dispose);
  final folder = Directory(services.folder);
  if (folder.existsSync()) {
    for (final f in folder.listSync().whereType<File>()) {
      final name = f.uri.pathSegments.last;
      if (name.startsWith('coinbree.db') || name == 'import.tmp') {
        await attempt(() => deleteFile(f));
      }
    }
  }
  await attempt(services.secrets.deleteAll);
  if (first != null) Error.throwWithStackTrace(first!, firstTrace!);
}
