import 'package:flutter/services.dart';

/// Android refuses screenshots of CoinBree (FLAG_SECURE, set before the
/// first frame). Only a build started with invented demo data, and never a
/// release build, may lift that, so the store screenshots can be taken.
const screenChannel = MethodChannel('tech.loable.coinbree/screen');

bool demoAllowsCapture({required bool demo, required bool release}) =>
    demo && !release;

/// Asks Android to allow capture when [demoAllowsCapture]. The Android side
/// also refuses in a release build. Other platforms have no such channel.
Future<void> allowCaptureForDemo({
  required bool demo,
  required bool release,
  MethodChannel channel = screenChannel,
}) async {
  if (!demoAllowsCapture(demo: demo, release: release)) return;
  try {
    await channel.invokeMethod<void>('allowCapture');
  } on MissingPluginException {
    // Not Android: nothing blocks capture there.
  }
}
