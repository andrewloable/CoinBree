import 'dart:io';

/// Takes an exclusive lock on [path] without waiting. Returns the open file,
/// which the caller keeps for the life of the process, or null when another
/// process holds the lock. The OS releases the lock when the process ends,
/// a crash included. Plain dart:io, so a test can run it as a second process.
Future<RandomAccessFile?> claimSingleInstance(String path) async {
  final file = File(path);
  await file.parent.create(recursive: true);
  final raf = await file.open(mode: FileMode.append);
  try {
    await raf.lock(FileLock.exclusive);
    return raf;
  } on FileSystemException {
    await raf.close();
    return null;
  }
}
