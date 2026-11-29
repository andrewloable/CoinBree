import 'package:flutter/services.dart';

/// Answered by macos/Runner/MainFlutterWindow.swift.
const instanceChannel = MethodChannel('coinbree/instance');

/// Asks the OS to bring the already-running copy forward. Platforms without
/// the native half have nothing to do.
Future<void> activateRunningInstance() async {
  try {
    await instanceChannel.invokeMethod<void>('activateOther');
  } on MissingPluginException {
    // No native half on this platform.
  } on PlatformException {
    // The other copy could not be activated; this copy exits anyway.
  }
}
