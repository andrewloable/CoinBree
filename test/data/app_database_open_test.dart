import 'dart:io';
import 'dart:typed_data';

import 'package:coinbree/data/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

final keyA = Uint8List.fromList(List.filled(32, 1));
final keyB = Uint8List.fromList(List.filled(32, 2));

bool hasBytes(List<int> hay, List<int> needle) {
  outer:
  for (var i = 0; i + needle.length <= hay.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (hay[i + j] != needle[j]) continue outer;
    }
    return true;
  }
  return false;
}

void main() {
  late Directory tmp;
  late String path;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('coinbree-db-');
    path = '${tmp.path}/coinbree.db';
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<void> create(Uint8List key, {String value = 'v'}) async {
    final db = await AppDatabase.open(path: path, key: key);
    await db.into(db.settings).insert(SettingRow(key: 'k', value: value));
    await db.close();
  }

  test('the test SQLite is the encrypted build', () {
    final raw = sqlite3.openInMemory();
    expect(raw.select('PRAGMA cipher'), isNotEmpty);
    raw.close();
  });

  test('opens, writes and reads back with the right key', () async {
    await create(keyA);
    final db = await AppDatabase.open(path: path, key: keyA);
    expect((await db.select(db.settings).getSingle()).value, 'v');
    await db.close();
  });

  test('the file has no SQLite header', () async {
    await create(keyA);
    final head = File(path).readAsBytesSync().sublist(0, 16);
    expect(head, isNot([...'SQLite format 3'.codeUnits, 0]));
  });

  test('the file has no readable text', () async {
    const marker = 'coinbree-plain-marker-0123456789';
    await create(keyA, value: marker);
    expect(hasBytes(File(path).readAsBytesSync(), marker.codeUnits), isFalse);
  });

  test('the wrong key fails', () async {
    await create(keyA);
    await expectLater(
      AppDatabase.open(path: path, key: keyB),
      throwsA(isA<DatabaseKeyError>()),
    );
  });

  test('a file that is not a database fails', () async {
    File(path).writeAsStringSync('x' * 100);
    await expectLater(
      AppDatabase.open(path: path, key: keyA),
      throwsA(isA<DatabaseKeyError>()),
    );
  });

  test('a build without the cipher refuses to create the file', () async {
    await expectLater(
      AppDatabase.open(path: path, key: keyA, cipherQuery: 'SELECT 1 WHERE 0'),
      throwsA(isA<DatabaseNotEncrypted>()),
    );
    expect(File(path).existsSync(), isFalse);
  });

  test('a build without the cipher leaves an existing file alone', () async {
    await create(keyA);
    final length = File(path).lengthSync();
    await expectLater(
      AppDatabase.open(path: path, key: keyA, cipherQuery: 'SELECT 1 WHERE 0'),
      throwsA(isA<DatabaseNotEncrypted>()),
    );
    expect(File(path).lengthSync(), length);
  });

  test('a key of the wrong length is rejected', () async {
    await expectLater(
      AppDatabase.open(path: path, key: Uint8List(31)),
      throwsArgumentError,
    );
  });

  test('a failing key statement does not leak the key', () async {
    Object? error;
    try {
      await AppDatabase.open(
        path: path,
        key: keyA,
        keyPragma: 'no such pragma(',
      );
    } catch (e) {
      error = e;
    }
    expect(error, isA<DatabaseKeyError>());
    expect(error.toString(), isNot(contains('0101010101')));
  });
}
