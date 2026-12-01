import 'package:coinbree/security/device_auth.dart';

/// A DeviceAuth whose answers the test sets; it counts calls and records the
/// reasons.
final class FakeDeviceAuth implements DeviceAuth {
  bool isAvailable = true;
  bool nextResult = true;
  int calls = 0;
  final reasons = <String>[];

  /// Runs while the prompt is "open", for life-cycle events it causes.
  void Function()? onAuthenticate;

  @override
  Future<bool> available() async => isAvailable;

  @override
  Future<bool> authenticate(String reason) async {
    calls++;
    reasons.add(reason);
    onAuthenticate?.call();
    return nextResult;
  }
}
