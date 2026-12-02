import 'package:coinbree/startup.dart';
import 'package:coinbree/ui/settings/about_screen.dart';
import 'package:coinbree/version.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  late AppServices s;

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(500, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s = (await tester.runAsync(testServices))!;
    await tester.pumpWidget(testApp(s));
    await settle(tester);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await settle(tester);
    await tester.ensureVisible(find.text('About CoinBree'));
    await tester.tap(find.text('About CoinBree'));
    await settle(tester);
  }

  testWidgets('About shows the version', (tester) async {
    await open(tester);
    expect(find.widgetWithText(AppBar, 'About'), findsOneWidget);
    expect(find.text('Version $appVersion'), findsOneWidget);
    expect(find.text('CoinBree'), findsWidgets);
    await closeApp(tester, s);
  });

  testWidgets('the privacy sentences are shown word for word', (tester) async {
    await open(tester);
    expect(
      find.text(
        'CoinBree collects nothing. There is no analytics, no telemetry, no '
        'update check and no server. Your records are encrypted on each '
        'device and travel only between your own devices.',
      ),
      findsOneWidget,
    );
    expect(find.text(repositoryAddress), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('Open source licences opens the licence page', (tester) async {
    await open(tester);
    await tester.tap(find.text('Open source licences'));
    await settle(tester);
    expect(find.byType(LicensePage), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('the screen has no control that opens a network address', (
    tester,
  ) async {
    await open(tester);
    final about = find.byType(AboutScreen);
    Finder inAbout(Finder f) => find.descendant(of: about, matching: f);
    // Open source licences, the back button and Copy address (an
    // IconButton is a ButtonStyleButton in Material 3), nothing else. Copy
    // address puts the text on the clipboard; nothing opens it.
    expect(
      inAbout(find.byWidgetPredicate((w) => w is ButtonStyleButton)),
      findsNWidgets(3),
    );
    expect(inAbout(find.text('Open source licences')), findsOneWidget);
    expect(inAbout(find.byType(BackButton)), findsOneWidget);
    expect(inAbout(find.byTooltip('Copy address')), findsOneWidget);
    // Only the three buttons themselves are tappable.
    expect(inAbout(find.byType(InkWell)), findsNWidgets(3));
    expect(inAbout(find.byType(SelectableText)), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('about copies the address', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await open(tester);
    await tester.tap(find.byTooltip('Copy address'));
    await settle(tester);
    expect(copied, repositoryAddress);
    expect(find.text('Address copied'), findsOneWidget);
    await closeApp(tester, s);
  });
}
