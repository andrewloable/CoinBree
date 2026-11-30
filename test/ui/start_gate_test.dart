import 'dart:async';

import 'package:coinbree/startup.dart';
import 'package:coinbree/ui/start_gate.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

const hint =
    'If your computer asks whether CoinBree may use its key, allow it.';

void main() {
  testWidgets('shows the opening screen at once', (tester) async {
    await tester.pumpWidget(StartGate(start: Completer<AppServices>().future));
    expect(find.text('Opening CoinBree...'), findsOneWidget);
  });

  testWidgets('adds the keychain hint after 5 s', (tester) async {
    await tester.pumpWidget(StartGate(start: Completer<AppServices>().future));
    await tester.pump(const Duration(seconds: 4));
    expect(find.text(hint), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(hint), findsOneWidget);
  });

  testWidgets('shows the app when start-up ends', (tester) async {
    final s = (await tester.runAsync(testServices))!;
    await tester.pumpWidget(StartGate(start: Future.value(s)));
    await settle(tester);
    expect(find.widgetWithText(AppBar, 'Home'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('shows the failure screen on StartFailure', (tester) async {
    final start = Completer<AppServices>();
    await tester.pumpWidget(StartGate(start: start.future));
    start.completeError(const StartFailure(StartProblem.keyMissing));
    await tester.pumpAndSettle();
    expect(find.textContaining('key is gone'), findsOneWidget);
  });
}
