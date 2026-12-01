import 'package:coinbree/security/local_password.dart';
import 'package:coinbree/security/sodium_loader.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/ui/lock/confirm_unlock.dart';
import 'package:coinbree/ui/shell/app_shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_device_auth.dart';
import '../support/test_app.dart';

void main() {
  late AppServices s;
  late FakeDeviceAuth auth;

  /// The app, unlocked. [device]: the device can authenticate (and the lock
  /// is on); otherwise the lock is off, with [password] set if given.
  Future<void> start(
    WidgetTester tester, {
    bool device = false,
    String? password,
  }) async {
    auth = FakeDeviceAuth()..isAvailable = device;
    s = (await tester.runAsync(() async {
      final s = await testServices(auth: auth, lock: device);
      if (password != null) {
        await LocalPassword(s.secrets, await loadSodium()).set(password);
        await s.lock.init();
      }
      return s;
    }))!;
    await tester.pumpWidget(testApp(s));
    await settle(tester);
    expect(s.lock.locked, isFalse);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.runAsync(() => s.engine.stop());
    await settle(tester);
    await closeApp(tester, s);
  }

  /// Starts confirmUnlock; the answer lands in the returned list.
  List<bool> ask(WidgetTester tester) {
    final answer = <bool>[];
    confirmUnlock(
      tester.element(find.byType(AppShell)),
      reason: 'Show your sync key',
    ).then(answer.add);
    return answer;
  }

  Future<void> typePassword(WidgetTester tester, String text) async {
    await tester.enterText(find.widgetWithText(TextField, 'Password'), text);
    await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
    await settle(tester);
  }

  testWidgets('with device auth it asks the device and returns its answer', (
    tester,
  ) async {
    await start(tester, device: true);
    final before = auth.calls;
    var answer = ask(tester);
    await settle(tester);
    expect(answer, [true]);
    expect(auth.calls, before + 1);
    expect(auth.reasons.last, 'Show your sync key');
    auth.nextResult = false;
    answer = ask(tester);
    await settle(tester);
    expect(answer, [false]);
    expect(find.byType(AlertDialog), findsNothing);
    await close(tester);
  });

  testWidgets('with only a local password it asks for it', (tester) async {
    await start(tester, password: 'secret-pass');
    var answer = ask(tester);
    await settle(tester);
    expect(find.text('Show your sync key'), findsOneWidget);
    await typePassword(tester, 'wrong-pass');
    expect(find.text('Wrong password.'), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(answer, isEmpty);
    await typePassword(tester, 'secret-pass');
    expect(answer, [true]);
    expect(find.byType(AlertDialog), findsNothing);

    answer = ask(tester);
    await settle(tester);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(answer, [false]);
    expect(auth.calls, 0);
    await close(tester);
  });

  testWidgets('with nothing to ask it returns true without a dialog', (
    tester,
  ) async {
    await start(tester);
    final answer = ask(tester);
    await tester.pump();
    expect(find.byType(AlertDialog), findsNothing);
    await settle(tester);
    expect(answer, [true]);
    await close(tester);
  });
}
