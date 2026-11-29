import 'package:coinbree/data/settings_store.dart';
import 'package:coinbree/security/backup_exclusion.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/version.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

const leftOutIos =
    "CoinBree's data is left out of iCloud and computer backups.";
const warning = "Warning: this device may include CoinBree's data in backups.";

void main() {
  late AppServices s;

  Future<void> open(
    WidgetTester tester, {
    AppTheme? theme,
    TargetPlatform? platform,
    bool? iosAnswer,
  }) async {
    tester.view.physicalSize = const Size(500, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s = (await tester.runAsync(testServices))!;
    if (theme != null) await tester.runAsync(() => s.settings.setTheme(theme));
    if (iosAnswer != null) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            storageChannel,
            (c) async => c.method == 'isExcludedFromBackup' ? iosAnswer : null,
          );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(storageChannel, null),
      );
    }
    debugDefaultTargetPlatformOverride = platform;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.pumpWidget(testApp(s));
    await settle(tester);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) => closeApp(tester, s);

  testWidgets('choosing Dark stores it and the app turns dark', (tester) async {
    await open(tester);
    await tester.tap(find.text('Dark'));
    await settle(tester);
    expect(await tester.runAsync(() => s.settings.get('theme')), 'dark');
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );
    await close(tester);
  });

  testWidgets('the control shows the stored theme', (tester) async {
    await open(tester, theme: AppTheme.light);
    final seg = tester.widget<SegmentedButton<AppTheme>>(
      find.byType(SegmentedButton<AppTheme>),
    );
    expect(seg.selected, {AppTheme.light});
    await close(tester);
  });

  testWidgets('the encryption tile is always shown', (tester) async {
    await open(tester);
    expect(find.text('Stored encrypted on this device'), findsOneWidget);
    expect(
      find.text(
        "The database is encrypted with a key kept in this device's secure storage.",
      ),
      findsOneWidget,
    );
    await close(tester);
  });

  testWidgets('on Android the backup tile says data is left out', (
    tester,
  ) async {
    await open(tester, platform: TargetPlatform.android);
    expect(
      find.text(
        "CoinBree's data is left out of Google backups and device transfers.",
      ),
      findsOneWidget,
    );
    await close(tester);
  });

  testWidgets('on iOS the backup tile reports the system answer: excluded', (
    tester,
  ) async {
    await open(tester, platform: TargetPlatform.iOS, iosAnswer: true);
    expect(find.text(leftOutIos), findsOneWidget);
    expect(find.text(warning), findsNothing);
    await close(tester);
  });

  testWidgets(
    'on iOS the backup tile reports the system answer: not excluded',
    (tester) async {
      await open(tester, platform: TargetPlatform.iOS, iosAnswer: false);
      expect(find.text(warning), findsOneWidget);
      expect(find.text(leftOutIos), findsNothing);
      await close(tester);
    },
  );

  testWidgets('on iOS an error is a warning', (tester) async {
    await open(tester, platform: TargetPlatform.iOS);
    expect(find.text(warning), findsOneWidget);
    await close(tester);
  });

  testWidgets('on macOS there is no backup tile', (tester) async {
    await open(tester, platform: TargetPlatform.macOS);
    expect(find.text('Kept out of device backups'), findsNothing);
    await close(tester);
  });

  testWidgets('About shows the version', (tester) async {
    await open(tester);
    expect(
      find.text('CoinBree collects nothing. No analytics, no ads, no server.'),
      findsOneWidget,
    );
    expect(find.text('Version $appVersion'), findsOneWidget);
    await close(tester);
  });
}
