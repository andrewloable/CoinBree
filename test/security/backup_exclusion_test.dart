import 'package:coinbree/security/backup_exclusion.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  void answer(Object? Function(MethodCall) f) =>
      messenger.setMockMethodCallHandler(storageChannel, (c) async {
        calls.add(c);
        return f(c);
      });

  setUp(calls.clear);
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(storageChannel, null);
  });

  test('on iOS the folder is flagged', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    answer((_) => null);
    expect(await excludeFromBackup('/data'), isTrue);
    expect(calls.single.method, 'setExcludedFromBackup');
    expect(calls.single.arguments, '/data');
  });

  for (final p in [TargetPlatform.android, TargetPlatform.macOS]) {
    test('on ${p.name} nothing is called', () async {
      debugDefaultTargetPlatformOverride = p;
      answer((_) => null);
      expect(await excludeFromBackup('/data'), isFalse);
      expect(calls, isEmpty);
    });
  }

  test('a native failure on iOS is an error', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    answer((_) => throw PlatformException(code: 'io'));
    await expectLater(excludeFromBackup('/data'), throwsStateError);
  });

  test('a missing native side on iOS is an error', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await expectLater(excludeFromBackup('/data'), throwsStateError);
  });

  test('isExcludedFromBackup returns the native answer on iOS', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    answer((_) => true);
    expect(await isExcludedFromBackup('/data'), isTrue);
    expect(calls.single.method, 'isExcludedFromBackup');
  });

  test('isExcludedFromBackup is null elsewhere', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    answer((_) => true);
    expect(await isExcludedFromBackup('/data'), isNull);
    expect(calls, isEmpty);
  });
}
