import 'dart:io';

import 'package:coinbree/security/file_secret_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late String path;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('keys-');
    path = '${dir.path}/keys.json';
  });
  tearDown(() => dir.deleteSync(recursive: true));

  int mode(String p) => FileStat.statSync(p).mode & 0x1ff;

  test('write, read, delete and deleteAll', () async {
    final s = FileSecretStore(path);
    await s.write('a', '1');
    await s.write('b', '2');
    expect(await s.read('a'), '1');
    expect(await s.read('missing'), isNull);
    await s.delete('a');
    expect(await s.read('a'), isNull);
    expect(await s.read('b'), '2');
    await s.deleteAll();
    expect(await s.read('b'), isNull);
  });

  test('a first write makes a missing folder', () async {
    final deeper = '${dir.path}/new/keys.json';
    await FileSecretStore(deeper).write('a', '1');
    expect(await FileSecretStore(deeper).read('a'), '1');
  });

  test('a missing file reads as empty', () async {
    expect(await FileSecretStore(path).read('a'), isNull);
    expect(File(path).existsSync(), isFalse);
  });

  test('values survive a new instance on the same file', () async {
    await FileSecretStore(path).write('db_key', 'abc');
    expect(await FileSecretStore(path).read('db_key'), 'abc');
  });

  test('the file is readable only by the user', () async {
    await FileSecretStore(path).write('a', '1');
    expect(mode(path), 0x180);
  }, skip: Platform.isWindows ? 'no file modes on Windows' : false);

  test('the file has mode 600 before a secret is in it', () async {
    final seen = <(int, int)>[];
    final s = FileSecretStore(
      path,
      beforeSecretWritten: (temp) =>
          seen.add((mode(temp), File(temp).lengthSync())),
    );
    await s.write('a', 'secret');
    await s.write('b', 'more');
    expect(seen, [(0x180, 0), (0x180, 0)]);
  }, skip: Platform.isWindows ? 'no file modes on Windows' : false);

  test(
    'no secret is written when the mode cannot be set',
    () async {
      final s = FileSecretStore(path, chmod: 'false');
      await expectLater(s.write('a', 'secret'), throwsStateError);
      expect(dir.listSync(), isEmpty);
    },
    skip: Platform.isWindows ? 'no file modes on Windows' : false,
  );

  test('a damaged file is an error and is left alone', () async {
    File(path).writeAsStringSync('not json');
    final before = File(path).readAsBytesSync();
    final s = FileSecretStore(path);
    await expectLater(s.read('a'), throwsStateError);
    await expectLater(s.write('a', '1'), throwsStateError);
    await expectLater(s.deleteAll(), throwsStateError);
    expect(File(path).readAsBytesSync(), before);
    File(path).writeAsStringSync('[1, 2]');
    await expectLater(s.read('a'), throwsStateError);
  });

  test('a write replaces the file atomically', () async {
    final s = FileSecretStore(path);
    await s.write('a', '1');
    await s.write('a', '2');
    expect(dir.listSync().map((e) => e.uri.pathSegments.last), ['keys.json']);
  });

  test('values with quotes and non-ASCII characters round trip', () async {
    const v = 'He said "hi" — Café ₱ \\ \n end';
    await FileSecretStore(path).write('k', v);
    expect(await FileSecretStore(path).read('k'), v);
  });
}
