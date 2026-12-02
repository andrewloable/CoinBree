// The store screenshots, from invented demo data only. Run with
//   --dart-define=COINBREE_DEMO=true
// so the app seeds the demo data and, on Android, allows capture. It prints
// "SHOT <name>" when a screen is ready; tool/ui_tour.sh (iOS simulator) and
// tool/ui_tour_android.sh (Android emulator) take the pictures.
//
// With COINBREE_DEMO the app keeps its data in its own folder and under its
// own key names (lib/security/demo_storage.dart), so it never opens the
// library of whoever runs it. On macOS, where no tool can grab the window,
// it saves each frame itself as a PNG in that folder, under store_shots/.
// Without COINBREE_DEMO it refuses to run on macOS.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:coinbree/main.dart' as app;
import 'package:coinbree/security/demo_storage.dart';
import 'package:coinbree/security/device_auth.dart';
import 'package:coinbree/ui/app_scope.dart';
import 'package:coinbree/ui/shell/app_shell.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'lock_setup.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('store screenshots', (tester) async {
    tester.platformDispatcher.semanticsEnabledTestValue = false;
    addTearDown(tester.platformDispatcher.clearSemanticsEnabledTestValue);
    const demo = bool.fromEnvironment('COINBREE_DEMO');
    if (Platform.isMacOS && !demo) {
      markTestSkipped('needs --dart-define=COINBREE_DEMO=true on macOS');
      return;
    }

    Future<void> saveFrame(String name) async {
      // The root layer works in physical pixels.
      final view = tester.binding.renderViews.first;
      final image = await (view.debugLayer! as OffsetLayer).toImage(
        Offset.zero & view.flutterView.physicalSize,
      );
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final support = await getApplicationSupportDirectory();
      final dir = Directory(
        '${appFolder(support.path, demo: true)}/store_shots',
      )..createSync(recursive: true);
      File('${dir.path}/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    }

    Future<void> settle([int ms = 800]) async {
      for (var i = 0; i < ms ~/ 100; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> shot(String name) async {
      await settle();
      if (Platform.isMacOS) await tester.runAsync(() => saveFrame(name));
      debugPrint('SHOT $name');
      await Future<void>.delayed(const Duration(milliseconds: 2500));
      await tester.pump();
    }

    Future<void> tap(Finder f) async {
      for (var i = 0; i < 20 && f.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      // Below the fold of a short window: scroll the list to it.
      if (f.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          f,
          200,
          scrollable: find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .hitTestable()
              .last,
        );
      }
      await tester.ensureVisible(f.first);
      await settle(300);
      await tester.tap(f.first, warnIfMissed: false);
      await settle(900);
    }

    Future<void> tab(String label) async {
      final bar = find.byType(NavigationBar);
      final rail = find.byType(NavigationRail);
      await tap(
        find.descendant(
          of: bar.evaluate().isNotEmpty ? bar : rail,
          matching: find.text(label),
        ),
      );
    }

    // Every run starts from an empty demo library. Only the demo folder
    // (coinbree-demo) is cleared; the real one is never touched.
    if (demo) {
      final support = await getApplicationSupportDirectory();
      final old = Directory(appFolder(support.path, demo: true));
      if (old.existsSync()) old.deleteSync(recursive: true);
    }
    await app.runCoinBree(auth: NoDeviceAuth());
    await passLockSetup(tester);
    for (var i = 0; i < 60 && find.byType(AppShell).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await settle(2000);

    Future<void> screens(String theme) async {
      await tab('Home');
      await shot('$theme-1-home');
      await tap(find.byTooltip('Add'));
      if (find.byKey(const Key('pad-1')).evaluate().isNotEmpty) {
        for (final k in ['1', '2', '5', '0']) {
          await tap(find.byKey(Key('pad-$k')));
        }
      } else {
        // A wide window types the amount in a field: no keyboard in the
        // picture.
        await tester.enterText(find.byKey(const Key('amount-field')), '1250');
        FocusManager.instance.primaryFocus?.unfocus();
        await settle(900);
      }
      await shot('$theme-2-entry');
      await tester.binding.handlePopRoute();
      await settle(900);
      await tab('Transactions');
      await shot('$theme-3-transactions');
      await tab('Insights');
      await shot('$theme-4-insights');
      await tab('Settings');
      await tap(find.text('Your devices'));
      await shot('$theme-5-sync');
      await tester.pageBack();
      await settle(900);
      await tab('Home');
    }

    // Light on purpose: the theme follows the system, which may be dark.
    await tab('Settings');
    await tap(find.text('Light'));
    await screens('light');
    await tab('Settings');
    await tap(find.text('Dark'));
    await screens('dark');

    // The lock screen, last: the password was set by passLockSetup.
    final shell = tester.element(find.byType(AppShell));
    final lock = AppScope.read(shell).lock;
    lock.lockNow();
    await shot('dark-6-lock');
    await tester.enterText(
      find.widgetWithText(TextField, 'Password'),
      'device-test-pass',
    );
    await tap(find.widgetWithText(FilledButton, 'Unlock'));
    await settle(2000);
    debugPrint('SHOTS DONE');
  }, timeout: const Timeout(Duration(minutes: 10)));
}
