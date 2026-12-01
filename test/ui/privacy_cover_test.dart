import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/ui/lock/lock_screen.dart';
import 'package:coinbree/ui/lock/privacy_cover.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_device_auth.dart';
import '../support/test_app.dart';

void main() {
  late AppServices s;
  late FakeDeviceAuth auth;
  var now = 0;

  /// The app, unlocked, with an expense named Secret groceries on Home.
  Future<void> start(WidgetTester tester, {bool lockOn = true}) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    now = DateTime.utc(2026, 11, 28, 12).millisecondsSinceEpoch;
    auth = FakeDeviceAuth();
    s = (await tester.runAsync(() async {
      final s = await testServices(auth: auth, lock: lockOn, nowMs: () => now);
      final cash = (await s.accounts.watchAll().first).single.id;
      await s.txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: 4200,
        accountId: cash,
        name: 'Secret groceries',
        date: '2026-11-28',
      );
      return s;
    }))!;
    await tester.pumpWidget(testApp(s));
    await settle(tester);
    expect(s.lock.locked, isFalse);
  }

  Future<void> go(WidgetTester tester, AppLifecycleState state) async {
    tester.binding.handleAppLifecycleStateChanged(state);
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.runAsync(() => s.engine.stop());
    await settle(tester);
    await closeApp(tester, s);
  }

  final cover = find.byKey(privacyCoverKey);
  final secret = find.text('Secret groceries');

  bool secretPainted(WidgetTester tester) =>
      secret.hitTestable().evaluate().isNotEmpty;

  testWidgets('leaving the app covers it at once', (tester) async {
    await start(tester);
    expect(secretPainted(tester), isTrue);
    await go(tester, AppLifecycleState.inactive);
    expect(cover, findsOneWidget);
    expect(secretPainted(tester), isFalse);
    await close(tester);
  });

  testWidgets('returning within the timeout uncovers without a lock', (
    tester,
  ) async {
    await start(tester);
    await go(tester, AppLifecycleState.inactive);
    now += 10000;
    await go(tester, AppLifecycleState.resumed);
    await settle(tester);
    expect(cover, findsNothing);
    expect(secretPainted(tester), isTrue);
    expect(find.byType(LockScreen), findsNothing);
    await close(tester);
  });

  testWidgets('returning after the timeout shows the lock screen', (
    tester,
  ) async {
    await start(tester);
    auth.nextResult = false;
    await go(tester, AppLifecycleState.inactive);
    now += 61000;
    await go(tester, AppLifecycleState.resumed);
    await settle(tester);
    expect(cover, findsNothing);
    expect(find.widgetWithText(FilledButton, 'Unlock'), findsOneWidget);
    expect(secret, findsNothing);
    await close(tester);
  });

  for (final state in [AppLifecycleState.hidden, AppLifecycleState.paused]) {
    testWidgets('$state is treated like inactive', (tester) async {
      await start(tester);
      auth.nextResult = false;
      await go(tester, state);
      expect(cover, findsOneWidget);
      expect(secretPainted(tester), isFalse);
      now += 61000;
      // Back the way a platform comes back.
      if (state == AppLifecycleState.paused) {
        await go(tester, AppLifecycleState.hidden);
      }
      await go(tester, AppLifecycleState.inactive);
      await go(tester, AppLifecycleState.resumed);
      await settle(tester);
      expect(find.byType(LockScreen), findsOneWidget);
      await close(tester);
    });
  }

  testWidgets('the background time is taken at the first event', (
    tester,
  ) async {
    await start(tester);
    auth.nextResult = false;
    await go(tester, AppLifecycleState.inactive);
    now += 50000;
    await go(tester, AppLifecycleState.hidden);
    await go(tester, AppLifecycleState.paused);
    now += 11000;
    await go(tester, AppLifecycleState.hidden);
    await go(tester, AppLifecycleState.inactive);
    await go(tester, AppLifecycleState.resumed);
    await settle(tester);
    expect(s.lock.locked, isTrue);
    expect(find.byType(LockScreen), findsOneWidget);
    await close(tester);
  });

  testWidgets('with the lock off nothing is covered', (tester) async {
    await start(tester, lockOn: false);
    await go(tester, AppLifecycleState.inactive);
    expect(cover, findsNothing);
    expect(secretPainted(tester), isTrue);
    now += 3600000;
    await go(tester, AppLifecycleState.resumed);
    await settle(tester);
    expect(s.lock.locked, isFalse);
    await close(tester);
  });

  testWidgets('the cover shows no data: only the logo', (tester) async {
    await start(tester);
    await go(tester, AppLifecycleState.inactive);
    expect(
      find.descendant(of: cover, matching: find.byType(Text)),
      findsNothing,
    );
    expect(
      find.descendant(of: cover, matching: find.byType(Image)),
      findsOneWidget,
    );
    await close(tester);
  });
}
