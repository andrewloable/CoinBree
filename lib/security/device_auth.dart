import 'package:local_auth/local_auth.dart';

/// The device's own unlock: biometrics, or its PIN or password.
abstract interface class DeviceAuth {
  Future<bool> available();
  Future<bool> authenticate(String reason);
}

/// local_auth with device credentials allowed, so a failed fingerprint falls
/// back to the device's own PIN or password, which CoinBree never sees. Any
/// error counts as "this device cannot authenticate", never as a crash.
final class LocalAuthDeviceAuth implements DeviceAuth {
  LocalAuthDeviceAuth([LocalAuthentication? auth])
    : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  @override
  Future<bool> available() async {
    try {
      return await _auth.isDeviceSupported();
    } on Object {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
    } on Object {
      return false;
    }
  }
}

/// Where the platform has no device unlock.
final class NoDeviceAuth implements DeviceAuth {
  @override
  Future<bool> available() async => false;

  @override
  Future<bool> authenticate(String reason) async => false;
}
