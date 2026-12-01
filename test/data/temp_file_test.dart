import 'dart:io';
import 'dart:typed_data';

import 'package:coinbree/data/temp_file.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('temp-file-'));
  tearDown(() => dir.deleteSync(recursive: true));

  final bytes = Uint8List.fromList([1, 2, 3]);

  test('the file exists during the body and is gone afterwards', () async {
    String? seen;
    final r = await withTempFile(dir.path, 'a.json', bytes, (path) async {
      seen = path;
      expect(File(path).readAsBytesSync(), bytes);
      return 42;
    });
    expect(r, 42, reason: "the body's result is returned");
    expect(seen, '${dir.path}/export/a.json');
    expect(File(seen!).existsSync(), isFalse);
  });

  test('the file is removed when the body throws', () async {
    late String seen;
    await expectLater(
      withTempFile(dir.path, 'b.csv', bytes, (path) async {
        seen = path;
        throw StateError('share failed');
      }),
      throwsStateError,
    );
    expect(File(seen).existsSync(), isFalse);
  });

  test('removeLeftoverExports deletes the folder', () async {
    File('${dir.path}/export/old.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('x');
    await removeLeftoverExports(dir.path);
    expect(Directory('${dir.path}/export').existsSync(), isFalse);
    await removeLeftoverExports(dir.path);
  });
}
