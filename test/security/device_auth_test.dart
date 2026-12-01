import 'package:coinbree/security/device_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';

/// local_auth with its answers set by the test.
final class FakeLocalAuth implements LocalAuthentication {
  bool supported = true;
  bool result = true;
  Object? throws;
  bool? lastBiometricOnly;
  String? lastReason;

  @override
  Future<bool> isDeviceSupported() async {
    if (throws != null) throw throws!;
    return supported;
  }

  /// authenticate, read through its named arguments (its message types are
  /// not exported by local_auth).
  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName != #authenticate) return super.noSuchMethod(i);
    lastBiometricOnly = i.namedArguments[#biometricOnly] as bool? ?? false;
    lastReason = i.namedArguments[#localizedReason] as String?;
    if (throws != null) return Future<bool>.error(throws!);
    return Future.value(result);
  }
}

void main() {
  late FakeLocalAuth fake;
  late DeviceAuth auth;
  final failures = <Object>[
    PlatformException(code: 'NotAvailable'),
    MissingPluginException('no plugin'),
    Exception('anything'),
  ];

  setUp(() {
    fake = FakeLocalAuth();
    auth = LocalAuthDeviceAuth(fake);
  });

  test('available when the device is supported', () async {
    expect(await auth.available(), isTrue);
  });

  test('not available when it is not supported', () async {
    fake.supported = false;
    expect(await auth.available(), isFalse);
  });

  test('not available when the plugin throws', () async {
    for (final e in failures) {
      fake.throws = e;
      expect(await auth.available(), isFalse, reason: '$e');
    }
  });

  test('authenticate returns the plugin answer', () async {
    expect(await auth.authenticate('Unlock CoinBree'), isTrue);
    fake.result = false;
    expect(await auth.authenticate('Unlock CoinBree'), isFalse);
  });

  test("authenticate allows the device's own PIN or password", () async {
    await auth.authenticate('Unlock CoinBree');
    expect(fake.lastBiometricOnly, isFalse);
  });

  test('authenticate passes the reason', () async {
    await auth.authenticate('Show the sync key');
    expect(fake.lastReason, 'Show the sync key');
  });

  test('authenticate is false when the plugin throws', () async {
    for (final e in failures) {
      fake.throws = e;
      expect(await auth.authenticate('Unlock CoinBree'), isFalse, reason: '$e');
    }
  });

  test('NoDeviceAuth is never available and never authenticates', () async {
    final none = NoDeviceAuth();
    expect(await none.available(), isFalse);
    expect(await none.authenticate('Unlock CoinBree'), isFalse);
  });

  test('the default uses the real plugin', () {
    expect(LocalAuthDeviceAuth(), isA<DeviceAuth>());
  });
}
