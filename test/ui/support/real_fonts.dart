import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Loads Roboto (also under the iOS system font's names) and the Material
/// icons from the Flutter SDK, so text in a
/// widget test has real widths. The default test font draws every letter as
/// a square one em wide, which makes any width check meaningless.
///
/// `flutter test` sets FLUTTER_ROOT. Without it the calling test is skipped
/// with a message and this returns false.
Future<bool> loadRealFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) {
    markTestSkipped('FLUTTER_ROOT is not set: no real fonts to measure with');
    return false;
  }
  final dir = '$root/bin/cache/artifacts/material_fonts';
  Future<ByteData> read(String name) async =>
      ByteData.sublistView(File('$dir/$name').readAsBytesSync());
  // iOS text uses the system font, which the SDK does not ship; Roboto
  // stands in for it under its names, close enough in width.
  for (final family in [
    'Roboto',
    'CupertinoSystemText',
    'CupertinoSystemDisplay',
    '.AppleSystemUIFont',
  ]) {
    await (FontLoader(family)
          ..addFont(read('Roboto-Regular.ttf'))
          ..addFont(read('Roboto-Medium.ttf')))
        .load();
  }
  await (FontLoader(
    'MaterialIcons',
  )..addFont(read('MaterialIcons-Regular.otf'))).load();
  return true;
}
