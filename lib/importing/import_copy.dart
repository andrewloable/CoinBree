import 'dart:io';

// On phones the chosen file is not always a path the app can open, so it is
// copied into the app's own folder first. That copy is the user's finance
// data in plain form: it never outlives the operation.

String importCopyPath(String folder) => '$folder/import.tmp';

/// Writes [source] to the copy, runs [body] on it, and deletes the copy
/// however that ends.
Future<T> withImportCopy<T>(
  String folder,
  Stream<List<int>> source,
  Future<T> Function(String path) body,
) async {
  final file = File(importCopyPath(folder));
  try {
    final sink = file.openWrite();
    try {
      await sink.addStream(source);
    } finally {
      await sink.close();
    }
    return await body(file.path);
  } finally {
    if (file.existsSync()) file.deleteSync();
  }
}

/// For a copy left behind when the app was stopped mid-import.
Future<void> removeLeftoverImportCopy(String folder) async {
  final file = File(importCopyPath(folder));
  if (file.existsSync()) file.deleteSync();
}
