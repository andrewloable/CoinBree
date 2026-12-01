import 'dart:convert';
import 'dart:io';

import 'package:coinbree/sync/instance_activation.dart';
import 'package:coinbree/sync/single_instance.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late String path;
  final open = <RandomAccessFile>[];
  final helpers = <Process>[];

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('coinbree-lock-');
    path = '${tmp.path}/sub/instance.lock';
  });

  tearDown(() async {
    for (final h in helpers) {
      h.kill();
    }
    helpers.clear();
    for (final f in open) {
      await f.close();
    }
    open.clear();
    tmp.deleteSync(recursive: true);
  });

  /// Starts the helper and returns it with its first output line.
  Future<(Process, String)> helper() async {
    final p = await Process.start('dart', [
      '--packages=test/support/no_packages.json',
      'test/support/hold_instance.dart',
      path,
    ]);
    helpers.add(p);
    final line = await p.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .first
        .timeout(const Duration(seconds: 60));
    return (p, line);
  }

  test('the first claim gets the lock and creates the file', () async {
    final f = await claimSingleInstance(path);
    expect(f, isNotNull);
    open.add(f!);
    expect(File(path).existsSync(), isTrue);
  });

  test('a second process cannot claim while the first holds', () async {
    final (_, line) = await helper();
    expect(line, 'held');
    expect(await claimSingleInstance(path), isNull);
  });

  test('the lock is free again when the holder ends', () async {
    final (p, line) = await helper();
    expect(line, 'held');
    await p.stdin.close();
    await p.exitCode.timeout(const Duration(seconds: 30));
    final f = await claimSingleInstance(path);
    expect(f, isNotNull);
    open.add(f!);
  });

  test('a second process is refused while the test holds', () async {
    final f = await claimSingleInstance(path);
    open.add(f!);
    final (_, line) = await helper();
    expect(line, 'refused');
  });

  group('activateRunningInstance', () {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(instanceChannel, null));

    test('calls the native side', () async {
      final seen = <String>[];
      messenger.setMockMethodCallHandler(instanceChannel, (call) async {
        seen.add(call.method);
        return null;
      });
      await activateRunningInstance();
      expect(seen, ['activateOther']);
    });

    test('survives a missing native side', () async {
      await activateRunningInstance();
    });

    test('survives a native error', () async {
      messenger.setMockMethodCallHandler(instanceChannel, (call) async {
        throw PlatformException(code: 'boom');
      });
      await activateRunningInstance();
    });
  });
}
