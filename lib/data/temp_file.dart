import 'dart:io';
import 'dart:typed_data';

// An export handed to a phone's share sheet must be a file first. That file
// is the user's records in plain form: it never outlives the share.

String _exportFolder(String folder) => '$folder/export';

/// Writes [bytes] to the export folder as [name], runs [body] on its path,
/// and deletes the file however that ends.
Future<T> withTempFile<T>(
  String folder,
  String name,
  Uint8List bytes,
  Future<T> Function(String path) body,
) async {
  final file = File('${_exportFolder(folder)}/$name');
  try {
    await file.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
    return await body(file.path);
  } finally {
    if (file.existsSync()) file.deleteSync();
  }
}

/// For a file left behind when the app was stopped during a share.
Future<void> removeLeftoverExports(String folder) async {
  final dir = Directory(_exportFolder(folder));
  if (dir.existsSync()) await dir.delete(recursive: true);
}
