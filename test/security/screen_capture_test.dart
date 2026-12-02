import 'package:coinbree/security/screen_capture.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/screen');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('only demo data in a build that is not for release', () {
    expect(demoAllowsCapture(demo: true, release: false), isTrue);
    expect(demoAllowsCapture(demo: true, release: true), isFalse);
    expect(demoAllowsCapture(demo: false, release: false), isFalse);
    expect(demoAllowsCapture(demo: false, release: true), isFalse);
  });

  Future<List<String>> callsFor({
    required bool demo,
    required bool release,
  }) async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    await allowCaptureForDemo(demo: demo, release: release, channel: channel);
    return calls;
  }

  test('a demo debug build asks the platform once', () async {
    expect(await callsFor(demo: true, release: false), ['allowCapture']);
  });

  test('a release build never asks', () async {
    expect(await callsFor(demo: true, release: true), isEmpty);
  });

  test('without demo data nothing is asked', () async {
    expect(await callsFor(demo: false, release: false), isEmpty);
  });

  test('a platform without the channel is fine', () async {
    await allowCaptureForDemo(demo: true, release: false, channel: channel);
  });

  test('the real channel name', () {
    expect(screenChannel.name, 'tech.loable.coinbree/screen');
  });
}
