import 'package:coinbree/security/backup_exclusion.dart';
import 'package:coinbree/startup.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

const keepRunning = 'Keep running in the menu bar when the window is closed';

void main() {
  late AppServices s;

  Future<void> openSettings(WidgetTester tester, TargetPlatform p) async {
    tester.view.physicalSize = const Size(500, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s = (await tester.runAsync(testServices))!;
    // The iOS backup tile asks the system; answer for it.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      storageChannel,
      (c) async => true,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        storageChannel,
        null,
      ),
    );
    debugDefaultTargetPlatformOverride = p;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.pumpWidget(testApp(s));
    await settle(tester);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await settle(tester);
  }

  testWidgets('the switch is shown on macOS and bound to the setting', (
    tester,
  ) async {
    await openSettings(tester, TargetPlatform.macOS);
    expect(find.text(keepRunning), findsOneWidget);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isTrue,
    );
    await tester.tap(find.text(keepRunning));
    await settle(tester);
    expect(
      await tester.runAsync(() => s.settings.get('keep_running')),
      'false',
    );
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isFalse,
    );
    await closeApp(tester, s);
  });

  for (final p in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('the switch is not shown on ${p.name}', (tester) async {
      await openSettings(tester, p);
      expect(find.text(keepRunning), findsNothing);
      await closeApp(tester, s);
    });
  }
}
