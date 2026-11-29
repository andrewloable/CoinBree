import 'dart:io';

import 'package:coinbree/importing/import_copy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('coinbree-copy-'));
  tearDown(() => tmp.deleteSync(recursive: true));

  File copy() => File(importCopyPath(tmp.path));
  Stream<List<int>> bytes() => Stream.fromIterable([
    [1, 2],
    [3],
  ]);

  test('the copy exists while the body runs and is gone afterwards', () async {
    await withImportCopy(tmp.path, bytes(), (path) async {
      expect(path, copy().path);
      expect(File(path).readAsBytesSync(), [1, 2, 3]);
    });
    expect(copy().existsSync(), isFalse);
  });

  test('the copy is removed when the body throws', () async {
    await expectLater(
      withImportCopy(tmp.path, bytes(), (_) async => throw StateError('boom')),
      throwsStateError,
    );
    expect(copy().existsSync(), isFalse);
  });

  test('the copy is removed when writing fails', () async {
    Stream<List<int>> broken() async* {
      yield [1, 2];
      throw const FileSystemException('read failed');
    }

    var ran = false;
    await expectLater(
      withImportCopy(tmp.path, broken(), (_) async => ran = true),
      throwsA(isA<FileSystemException>()),
    );
    expect(ran, isFalse);
    expect(copy().existsSync(), isFalse);
  });

  test("the body's result is returned", () async {
    expect(await withImportCopy(tmp.path, bytes(), (_) async => 42), 42);
  });

  test('removeLeftoverImportCopy deletes a leftover and does nothing when there is none', () async {
    copy().writeAsStringSync('left over');
    await removeLeftoverImportCopy(tmp.path);
    expect(copy().existsSync(), isFalse);
    await removeLeftoverImportCopy(tmp.path);
    await removeLeftoverImportCopy('${tmp.path}/missing-folder');
  });
}
