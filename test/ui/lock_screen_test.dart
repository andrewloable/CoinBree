import 'dart:io';

import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/security/local_password.dart';
import 'package:coinbree/security/lock_controller.dart';
import 'package:coinbree/security/sodium_loader.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/ui/lock/lock_screen.dart';
import 'package:coinbree/ui/shell/app_shell.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_device_auth.dart';
import '../support/test_app.dart';

void main() {
  late AppServices s;
  late FakeDeviceAuth auth;
  var now = 0;

  /// The app with an expense named Secret groceries on Home. By default the
  /// device can authenticate and its first answer is no, so the app stays
  /// locked.
  Future<void> start(
    WidgetTester tester, {
    bool device = true,
    bool firstAnswer = false,
    String? password,
    bool lockOn = true,
  }) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    now = DateTime.utc(2026, 11, 28, 12).millisecondsSinceEpoch;
    auth = FakeDeviceAuth()
      ..isAvailable = device
      ..nextResult = firstAnswer;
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
      if (password != null) {
        await LocalPassword(s.secrets, await loadSodium()).set(password);
        await s.lock.init();
      }
      return s;
    }))!;
    await tester.pumpWidget(testApp(s));
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await settle(tester);
  }

  Future<void> type(WidgetTester tester, String label, String text) async {
    await tester.enterText(find.widgetWithText(TextField, label), text);
    await tester.pump();
  }

  FilledButton button(WidgetTester tester, String text) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, text));

  bool inSemantics(WidgetTester tester, String text) {
    var found = false;
    bool visit(SemanticsNode n) {
      if (n.label.contains(text) || n.value.contains(text)) found = true;
      n.visitChildren(visit);
      return true;
    }

    for (final view in tester.binding.renderViews) {
      final root = view.owner?.semanticsOwner?.rootSemanticsNode;
      if (root != null) visit(root);
    }
    return found;
  }

  Future<void> passwordUnlock(WidgetTester tester, String text) async {
    await type(tester, 'Password', text);
    await tap(tester, find.widgetWithText(FilledButton, 'Unlock'));
  }

  Future<void> close(WidgetTester tester) async {
    await tester.runAsync(() => s.engine.stop());
    await settle(tester);
    await closeApp(tester, s);
  }

  Set<String> lockScreenTexts(WidgetTester tester) => {
    for (final t in tester.widgetList<Text>(
      find.descendant(of: find.byType(LockScreen), matching: find.byType(Text)),
    ))
      t.data ?? t.textSpan!.toPlainText(),
  };

  testWidgets('a locked app shows the lock screen and none of the data', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await start(tester);
    expect(find.widgetWithText(FilledButton, 'Unlock'), findsOneWidget);
    expect(find.text('Secret groceries'), findsNothing);
    expect(
      find.text('Secret groceries', skipOffstage: false),
      findsWidgets,
      reason: 'the app stays mounted underneath',
    );
    expect(inSemantics(tester, 'Secret groceries'), isFalse);
    expect(inSemantics(tester, 'Unlock'), isTrue);
    semantics.dispose();
    await close(tester);
  });

  testWidgets('device mode asks once by itself', (tester) async {
    await start(tester);
    expect(auth.calls, 1);
    expect(auth.reasons.single, 'Unlock CoinBree');
    await settle(tester);
    expect(auth.calls, 1);
    await close(tester);
  });

  testWidgets('a successful device unlock shows the app', (tester) async {
    final semantics = tester.ensureSemantics();
    await start(tester, firstAnswer: true);
    expect(s.lock.locked, isFalse);
    expect(find.text('Secret groceries'), findsWidgets);
    expect(find.byType(LockScreen), findsNothing);
    expect(inSemantics(tester, 'Secret groceries'), isTrue);
    semantics.dispose();
    await close(tester);
  });

  testWidgets('a failed device unlock stays locked and Unlock tries again', (
    tester,
  ) async {
    await start(tester);
    expect(s.lock.locked, isTrue);
    auth.nextResult = true;
    await tap(tester, find.widgetWithText(FilledButton, 'Unlock'));
    expect(auth.calls, 2);
    expect(find.text('Secret groceries'), findsWidgets);
    await close(tester);
  });

  group('password mode', () {
    Future<void> startWithPassword(WidgetTester tester) =>
        start(tester, device: false, password: 'secret-pass');

    testWidgets('unlocks with the right password', (tester) async {
      await startWithPassword(tester);
      expect(s.lock.mode, LockMode.password);
      expect(auth.calls, 0);
      await passwordUnlock(tester, 'secret-pass');
      expect(find.text('Secret groceries'), findsWidgets);
      await close(tester);
    });

    testWidgets('a wrong password says so', (tester) async {
      await startWithPassword(tester);
      await passwordUnlock(tester, 'wrong-pass');
      expect(find.text('Wrong password.'), findsOneWidget);
      expect(s.lock.locked, isTrue);
      await close(tester);
    });

    testWidgets('the password field hides and shows the text', (tester) async {
      await startWithPassword(tester);
      bool obscured() =>
          tester.widget<EditableText>(find.byType(EditableText)).obscureText;
      expect(obscured(), isTrue);
      await tap(tester, find.byTooltip('Show password'));
      expect(obscured(), isFalse);
      await tap(tester, find.byTooltip('Hide password'));
      expect(obscured(), isTrue);
      await close(tester);
    });

    testWidgets(
      'after the third wrong password the screen counts down and the button '
      'is disabled',
      (tester) async {
        await startWithPassword(tester);
        for (var i = 0; i < 3; i++) {
          await passwordUnlock(tester, 'wrong-$i');
        }
        expect(find.text('Try again in 5 seconds.'), findsOneWidget);
        expect(button(tester, 'Unlock').onPressed, isNull);
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Try again in 4 seconds.'), findsOneWidget);
        now += 5000;
        await tester.pump(const Duration(seconds: 4));
        expect(find.textContaining('Try again'), findsNothing);
        expect(button(tester, 'Unlock').onPressed, isNotNull);
        await passwordUnlock(tester, 'secret-pass');
        expect(find.text('Secret groceries'), findsWidgets);
        await close(tester);
      },
    );

    testWidgets('Forgot your password explains and asks for ERASE', (
      tester,
    ) async {
      await startWithPassword(tester);
      await tap(tester, find.text('Forgot your password?'));
      expect(
        find.text(
          'The password cannot be recovered. You can erase CoinBree on this '
          'device and link it again from another device. Everything on your '
          'other devices stays.',
        ),
        findsOneWidget,
      );
      await tap(tester, find.text('Erase this device'));
      await tester.enterText(find.byType(TextField).last, 'erase');
      await tester.pump();
      final erase = find.widgetWithText(FilledButton, 'Erase');
      expect(tester.widget<FilledButton>(erase).onPressed, isNull);
      await tester.enterText(find.byType(TextField).last, 'ERASE');
      await tester.pump();
      expect(tester.widget<FilledButton>(erase).onPressed, isNotNull);
      await tester.tap(erase);
      for (var i = 0; i < 20; i++) {
        await settle(tester, rounds: 2);
        if (find.textContaining('was erased').evaluate().isNotEmpty) break;
      }
      expect(File('${s.folder}/coinbree.db').existsSync(), isFalse);
      expect(
        find.text(
          'CoinBree was erased on this device. Close it and open it again.',
        ),
        findsOneWidget,
      );
      expect(find.byType(Text), findsOneWidget, reason: 'nothing else');
      expect(find.text('Secret groceries', skipOffstage: false), findsNothing);
      await closeApp(tester, s);
    });

    testWidgets('Cancel in the forgot dialog changes nothing', (tester) async {
      await startWithPassword(tester);
      await tap(tester, find.text('Forgot your password?'));
      await tap(tester, find.text('Cancel'));
      expect(find.text('Erase this device'), findsNothing);
      expect(find.byType(LockScreen), findsOneWidget);
      expect(File('${s.folder}/coinbree.db').existsSync(), isTrue);
      await passwordUnlock(tester, 'secret-pass');
      expect(find.text('Secret groceries'), findsWidgets);
      await close(tester);
    });

    testWidgets('the screen shows only its own words', (tester) async {
      await startWithPassword(tester);
      expect(lockScreenTexts(tester), {
        'CoinBree',
        'Password',
        'Unlock',
        'Forgot your password?',
      });
      await close(tester);
    });
  });

  testWidgets('setup mode needs two equal passwords of at least 6 characters', (
    tester,
  ) async {
    await start(tester, device: false);
    expect(s.lock.mode, LockMode.setupNeeded);
    expect(
      find.text(
        'Choose a password for CoinBree on this device. It stays on this '
        'device and cannot be recovered.',
      ),
      findsOneWidget,
    );
    await type(tester, 'Password', 'abc');
    await type(tester, 'Password again', 'abc');
    expect(button(tester, 'Set password').onPressed, isNull);
    expect(find.text('Use at least 6 characters.'), findsOneWidget);
    await type(tester, 'Password', 'longer-pass');
    await type(tester, 'Password again', 'longer-pasS');
    expect(button(tester, 'Set password').onPressed, isNull);
    await type(tester, 'Password again', 'longer-pass');
    expect(button(tester, 'Set password').onPressed, isNotNull);
    await tap(tester, find.widgetWithText(FilledButton, 'Set password'));
    expect(find.text('Secret groceries'), findsWidgets);
    expect(s.lock.mode, LockMode.password);
    await close(tester);
  });

  testWidgets('the app underneath keeps its state across a lock', (
    tester,
  ) async {
    await start(tester, firstAnswer: true);
    await tap(tester, find.byTooltip('Add'));
    for (final k in ['2', '5', '0']) {
      await tap(tester, find.byKey(Key('pad-$k')));
    }
    expect(find.text('₱250'), findsOneWidget);
    auth.nextResult = false;
    s.lock.lockNow();
    await settle(tester);
    expect(find.text('₱250'), findsNothing);
    expect(find.byType(LockScreen), findsOneWidget);
    auth.nextResult = true;
    await tap(tester, find.widgetWithText(FilledButton, 'Unlock'));
    expect(find.text('₱250'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Save'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a dialog is covered too', (tester) async {
    await start(tester, firstAnswer: true);
    showDialog<void>(
      context: tester.element(find.byType(AppShell)),
      builder: (_) => const AlertDialog(content: Text('A private dialog')),
    );
    await tester.pumpAndSettle();
    expect(find.text('A private dialog'), findsOneWidget);
    auth.nextResult = false;
    s.lock.lockNow();
    await settle(tester);
    expect(find.text('A private dialog'), findsNothing);
    expect(find.byType(LockScreen), findsOneWidget);
    await close(tester);
  });

  testWidgets('the device lock screen shows only its own words', (
    tester,
  ) async {
    await start(tester);
    expect(lockScreenTexts(tester), {'CoinBree', 'Unlock'});
    expect(
      find.descendant(
        of: find.byType(LockScreen),
        matching: find.byType(Image),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('₱'), findsNothing);
    expect(find.textContaining('Cash'), findsNothing);
    await close(tester);
  });

  group('keyboard focus', () {
    Future<void> ctrlN(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settle(tester);
    }

    final pad = find.byKey(const Key('pad-5'));

    testWidgets('Ctrl+N works after an unlock at start-up', (tester) async {
      // The real prompt takes a while: the shell is built while locked.
      await start(tester);
      auth.nextResult = true;
      await tap(tester, find.widgetWithText(FilledButton, 'Unlock'));
      expect(s.lock.locked, isFalse);
      await ctrlN(tester);
      expect(pad, findsOneWidget);
      await close(tester);
    });

    testWidgets('Ctrl+N works after lockNow and unlock', (tester) async {
      await start(tester, firstAnswer: true);
      auth.nextResult = false;
      s.lock.lockNow();
      await settle(tester);
      auth.nextResult = true;
      await tap(tester, find.widgetWithText(FilledButton, 'Unlock'));
      await ctrlN(tester);
      expect(pad, findsOneWidget);
      await close(tester);
    });

    testWidgets('Ctrl+N does nothing while locked', (tester) async {
      await start(tester);
      await ctrlN(tester);
      auth.nextResult = true;
      await tap(tester, find.widgetWithText(FilledButton, 'Unlock'));
      expect(pad, findsNothing);
      await close(tester);
    });

    testWidgets('focus returns to the open sheet', (tester) async {
      await start(tester, firstAnswer: true);
      tester.view.physicalSize = const Size(1200, 800);
      await settle(tester);
      await tap(tester, find.byTooltip('Add'));
      final field = find.byKey(const Key('amount-field'));
      tester.testTextInput.enterText('12');
      await settle(tester);
      expect(tester.widget<TextField>(field).controller!.text, '12');
      auth.nextResult = false;
      s.lock.lockNow();
      await settle(tester);
      auth.nextResult = true;
      await tap(tester, find.widgetWithText(FilledButton, 'Unlock'));
      final editable = find.descendant(
        of: field,
        matching: find.byType(EditableText),
      );
      expect(
        tester.widget<EditableText>(editable).focusNode.hasPrimaryFocus,
        isTrue,
      );
      tester.testTextInput.enterText('123');
      await settle(tester);
      expect(tester.widget<TextField>(field).controller!.text, '123');
      await close(tester);
    });
  });

  testWidgets('with the lock off the app is shown at once', (tester) async {
    await start(tester, lockOn: false);
    expect(find.text('Secret groceries'), findsWidgets);
    expect(find.byType(LockScreen), findsNothing);
    expect(auth.calls, 0);
    await close(tester);
  });
}
