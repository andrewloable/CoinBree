import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Started with a DeviceAuth that is never available, a new device asks for
/// CoinBree's own password before anything else: set one on the real
/// screen. A device that already has a password is not handled here; the
/// device tests expect a device with no data.
Future<void> passLockSetup(WidgetTester tester) async {
  final set = find.widgetWithText(FilledButton, 'Set password');
  for (var i = 0; i < 40 && set.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
  if (set.evaluate().isEmpty) return;
  for (final label in ['Password', 'Password again']) {
    await tester.enterText(
      find.widgetWithText(TextField, label),
      'device-test-pass',
    );
    await tester.pump();
  }
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle(const Duration(milliseconds: 600));
  await tester.tap(set);
  // Hashing the password takes a moment.
  for (var i = 0; i < 20 && set.evaluate().isNotEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
  await tester.pumpAndSettle();
}
