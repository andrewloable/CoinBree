import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Answered by ios/Runner/AppDelegate.swift.
const storageChannel = MethodChannel('coinbree/storage');

bool get _ios => defaultTargetPlatform == TargetPlatform.iOS;

/// Flags [path] as excluded from device backups on iOS. Android excludes
/// the whole app in its manifest; macOS has no such backup. On iOS a
/// failure must stop the app from writing data, so it throws StateError.
Future<bool> excludeFromBackup(String path) async {
  if (!_ios) return false;
  try {
    await storageChannel.invokeMethod<void>('setExcludedFromBackup', path);
    return true;
  } on PlatformException {
    throw StateError('backup exclusion failed');
  } on MissingPluginException {
    throw StateError('backup exclusion failed');
  }
}

/// The folder's flag on iOS; null elsewhere.
Future<bool?> isExcludedFromBackup(String path) async => _ios
    ? storageChannel.invokeMethod<bool>('isExcludedFromBackup', path)
    : null;
