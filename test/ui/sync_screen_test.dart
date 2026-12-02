import 'dart:math';

import 'package:coinbree/security/secret_store.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/sync/link_guest.dart';
import 'package:coinbree/sync/qr_payload.dart';
import 'package:coinbree/sync/sync_key.dart';
import 'package:coinbree/ui/app_scope.dart';
import 'package:coinbree/ui/sync/add_device_screen.dart';
import 'package:coinbree/ui/sync/sync_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../support/rpc_p2p_port.dart';
import '../support/test_app.dart';
import '../support/test_node.dart' hide settle, until;

/// The fixed time testServices runs on.
int fixedNow() => DateTime.utc(2026, 11, 28, 12).millisecondsSinceEpoch;

void main() {
  late FakeSwarmHub hub;
  late AppServices s;
  late List<TestNode> others;
  var factoryCalls = 0;

  setUp(() {
    hub = FakeSwarmHub();
    others = [];
    factoryCalls = 0;
  });

  Future<void> services(WidgetTester tester) async {
    tester.view.physicalSize = const Size(600, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s = (await tester.runAsync(
      () => testServices(
        portFactory: () async {
          factoryCalls++;
          return RpcP2pPort(FakeBareWorklet(hub: hub));
        },
      ),
    ))!;
  }

  /// Stops this device's sync first and lets the screen's queries finish:
  /// with a peer the engine keeps writing, and the database cannot close
  /// while a query started on the test's fake clock is still waiting.
  Future<void> close(WidgetTester tester) async {
    await tester.runAsync(() => s.engine.stop());
    await settle(tester);
    await closeApp(tester, s);
    await tester.runAsync(() async {
      for (final o in others) {
        await o.engine.stop();
        await o.port.dispose();
        await o.db.close();
      }
    });
  }

  /// Frames and real time, until [ok] holds (at most about 5 seconds).
  Future<void> waitFor(WidgetTester tester, bool Function() ok) async {
    for (var i = 0; i < 100 && !ok(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(ok(), isTrue);
  }

  Future<void> showSync(WidgetTester tester, {ScanForLink? scan}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          services: s,
          child: SyncScreen(scan: scan, nowMs: fixedNow),
        ),
      ),
    );
    await settle(tester);
  }

  Future<SyncKey> link(WidgetTester tester) async {
    final key = SyncKey.generate(Random(5));
    await tester.runAsync(() => s.engine.link(key));
    return key;
  }

  Future<TestNode> peer(WidgetTester tester, SyncKey key) async {
    // Made in real time: its fake network and database must not belong to
    // the widget test's fake clock.
    final n = (await tester.runAsync(
      () async => TestNode(hub, name: 'Tablet', nowMs: fixedNow),
    ))!;
    others.add(n);
    await tester.runAsync(() => n.engine.link(key));
    return n;
  }

  testWidgets('Settings shows the Sync tile with the status', (tester) async {
    await services(tester);
    await tester.pumpWidget(testApp(s));
    await settle(tester);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await settle(tester);
    expect(find.text('Your devices'), findsOneWidget);
    expect(
      find.text('This device is not linked to any other.'),
      findsOneWidget,
    );
    await close(tester);
  });

  testWidgets('an unlinked device says so and has started nothing', (
    tester,
  ) async {
    await services(tester);
    await showSync(tester);
    expect(
      find.text('This device is not linked to any other.'),
      findsOneWidget,
    );
    expect(find.text('Link this device to another'), findsOneWidget);
    expect(factoryCalls, 0);
    await tester.tap(find.text('Link this device to another'));
    await settle(tester);
    expect(find.text('Link to my other device'), findsOneWidget);
    await tester.pageBack();
    await settle(tester);
    await close(tester);
  });

  testWidgets('Add a device creates the key and shows the same QR code again', (
    tester,
  ) async {
    await services(tester);
    await showSync(tester);
    await tester.tap(find.text('Add a device'));
    await waitFor(tester, () => find.byType(QrImageView).evaluate().isNotEmpty);
    final stored = (await tester.runAsync(() => s.syncKeys.read()))!;
    String shown() =>
        (tester.widget<QrImageView>(find.byType(QrImageView)).key!
                as ValueKey<String>)
            .value;
    expect(shown(), KeyPayload(stored).encode());
    expect(shown(), startsWith('coinbree:k1:'));
    // The privacy warning sits in a box with a lock.
    expect(
      find.ancestor(
        of: find.textContaining('Keep this code private'),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Row &&
              w.children.any((c) => c is Icon && c.icon == Icons.lock_outline),
        ),
      ),
      findsOneWidget,
    );
    await tester.pageBack();
    await settle(tester);
    await tester.tap(find.text('Add a device'));
    await waitFor(tester, () => find.byType(QrImageView).evaluate().isNotEmpty);
    expect(shown(), KeyPayload(stored).encode());
    await close(tester);
  });

  testWidgets('Show the key as text shows 28 characters in 7 groups', (
    tester,
  ) async {
    await services(tester);
    final key = await link(tester);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (c) async {
        if (c.method == 'Clipboard.setData') {
          copied = (c.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await showSync(tester);
    await tester.tap(find.text('Add a device'));
    await waitFor(tester, () => find.byType(QrImageView).evaluate().isNotEmpty);
    await tester.tap(find.text('Show the key as text'));
    await tester.pumpAndSettle();
    expect(find.text(key.text), findsOneWidget);
    expect(key.text.split('-').map((g) => g.length), List.filled(7, 4));
    await tester.tap(find.byTooltip('Copy the key'));
    await tester.pumpAndSettle();
    expect(copied, key.text);
    await close(tester);
  });

  /// Links this device and a second one and waits, in real time, until the
  /// two are in sync, before any screen is shown.
  Future<TestNode> twoInSync(WidgetTester tester) async {
    final key = await link(tester);
    final p = await peer(tester, key);
    await tester.runAsync(() async {
      final w = Stopwatch()..start();
      while (s.engine.status.value.devices < 1 ||
          w.elapsed < const Duration(milliseconds: 300)) {
        if (w.elapsed > const Duration(seconds: 5)) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    return p;
  }

  testWidgets(
    'the device list, the status line and no way to remove a device',
    (tester) async {
      await services(tester);
      await twoInSync(tester);
      await showSync(tester);
      expect(find.text('In sync with 1 device'), findsOneWidget);
      await waitFor(tester, () => find.text('Tablet').evaluate().isNotEmpty);
      expect(find.text('This device'), findsOneWidget);
      expect(find.textContaining('Seen just now'), findsOneWidget);
      // The other device's row has no control at all; this device's has one.
      final other = find.ancestor(
        of: find.text('Tablet'),
        matching: find.byType(ListTile),
      );
      expect(
        find.descendant(of: other, matching: find.byType(IconButton)),
        findsNothing,
      );
      expect(find.byType(IconButton), findsOneWidget);
      expect(find.byType(Dismissible), findsNothing);
      expect(find.byType(PopupMenuButton<Object>), findsNothing);
      await close(tester);
    },
  );

  testWidgets('alone, the status says it is looking', (tester) async {
    await services(tester);
    await link(tester);
    await showSync(tester);
    await waitFor(
      tester,
      () => find.text('Looking for your devices').evaluate().isNotEmpty,
    );
    await close(tester);
  });

  testWidgets('a device that has not been seen says so', (tester) async {
    await services(tester);
    await link(tester);
    await tester.runAsync(
      () => s.devices.addKnown(['e' * 64], selfId: s.engine.deviceId!),
    );
    await showSync(tester);
    await waitFor(
      tester,
      () => find.text('Unknown device').evaluate().isNotEmpty,
    );
    expect(find.textContaining('Not seen yet'), findsOneWidget);
    await close(tester);
  });

  testWidgets('renaming this device', (tester) async {
    await services(tester);
    await link(tester);
    await showSync(tester);
    await waitFor(tester, () => find.text('This device').evaluate().isNotEmpty);
    await tester.tap(find.byTooltip('Rename this device'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Work Mac');
    await tester.tap(find.text('Save'));
    await waitFor(tester, () => find.text('Work Mac').evaluate().isNotEmpty);
    await close(tester);
  });

  testWidgets('a warning is shown when there is one', (tester) async {
    await services(tester);
    final key = await link(tester);
    final p = await peer(tester, key);
    await tester.runAsync(() async {
      await p.addTxn('t1');
      await p.engine.ownLog!.append([
        Uint8List.fromList(List.generate(64, (i) => i)),
      ]);
      await p.addTxn('t2');
    });
    await showSync(tester);
    await waitFor(
      tester,
      () => find
          .text(
            '1 entries from another device could not be read and were skipped.',
          )
          .evaluate()
          .isNotEmpty,
    );
    await close(tester);
  });

  testWidgets('Create a new sync key asks first', (tester) async {
    await services(tester);
    final key = await link(tester);
    await showSync(tester);
    await waitFor(
      tester,
      () => find.text('Create a new sync key').evaluate().isNotEmpty,
    );
    await tester.ensureVisible(find.text('Create a new sync key'));
    await tester.tap(find.text('Create a new sync key'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await tester.runAsync(() => s.syncKeys.read()), key);
    await tester.tap(find.text('Create a new sync key'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create a new key'));
    await waitFor(tester, () => find.byType(QrImageView).evaluate().isNotEmpty);
    expect(await tester.runAsync(() => s.syncKeys.read()), isNot(key));
    await close(tester);
  });

  group('on a phone', () {
    void android() {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
    }

    testWidgets('scanning a link code hands the key over', (tester) async {
      android();
      await services(tester);
      final key = await link(tester);
      final events = <GuestEvent>[];
      await tester.runAsync(() async {
        final g = LinkGuest(
          portFactory: () async => RpcP2pPort(FakeBareWorklet(hub: hub)),
          deviceName: 'New Mac',
        );
        g.start().listen(events.add);
        while (events.whereType<GuestShowing>().isEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      final payload = events.whereType<GuestShowing>().single.payload;
      await showSync(tester, scan: (_) async => payload);
      await tester.tap(find.text('Add a device'));
      await waitFor(
        tester,
        () => find.text('The other device cannot scan').evaluate().isNotEmpty,
      );
      await tester.tap(find.text('The other device cannot scan'));
      await waitFor(
        tester,
        () => find.text('Linked New Mac.').evaluate().isNotEmpty,
      );
      expect((events.last as GuestLinked).key, key);
      await close(tester);
    });

    testWidgets('scanning a key code where a link code is expected explains', (
      tester,
    ) async {
      android();
      await services(tester);
      final key = await link(tester);
      await showSync(tester, scan: (_) async => KeyPayload(key));
      await tester.tap(find.text('Add a device'));
      await waitFor(
        tester,
        () => find.text('The other device cannot scan').evaluate().isNotEmpty,
      );
      await tester.tap(find.text('The other device cannot scan'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'That is a sync key code, not a link code. On the other device '
          'choose "Show a code".',
        ),
        findsOneWidget,
      );
      await close(tester);
    });
  });

  testWidgets('the scan button is not shown on macOS', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await services(tester);
    await link(tester);
    await showSync(tester);
    await tester.tap(find.text('Add a device'));
    await waitFor(tester, () => find.byType(QrImageView).evaluate().isNotEmpty);
    expect(find.text('The other device cannot scan'), findsNothing);
    await close(tester);
  });

  testWidgets('the three limits are stated', (tester) async {
    await services(tester);
    await link(tester);
    await showSync(tester);
    await waitFor(
      tester,
      () => find.text('How sync works').evaluate().isNotEmpty,
    );
    for (final line in howSyncWorks) {
      expect(find.text(line), findsOneWidget);
    }
    expect(find.text('Link this device to another set'), findsOneWidget);
    await close(tester);
  });

  test('seen times in words', () {
    const now = 10 * 24 * 3600 * 1000;
    expect(seenText(null, now), 'Not seen yet');
    expect(seenText(now - 30 * 1000, now), 'Seen just now');
    expect(seenText(now - 60 * 1000, now), 'Seen 1 minute ago');
    expect(seenText(now - 5 * 60 * 1000, now), 'Seen 5 minutes ago');
    expect(seenText(now - 3600 * 1000, now), 'Seen 1 hour ago');
    expect(seenText(now - 3 * 3600 * 1000, now), 'Seen 3 hours ago');
    expect(seenText(now - 30 * 3600 * 1000, now), 'Seen yesterday');
    expect(seenText(now - 5 * 24 * 3600 * 1000, now), startsWith('Seen Jan'));
  });

  test('secret names are as before', () {
    expect(syncKeyName, 'sync_key');
  });

  testWidgets('not linked explains sync and each button', (tester) async {
    await services(tester);
    await showSync(tester);
    expect(find.text(howSyncWorks.first), findsOneWidget);
    expect(find.text('Use CoinBree on more than one device'), findsOneWidget);
    expect(
      find.text('Use this on the device that already has your records.'),
      findsOneWidget,
    );
    expect(find.text('Use this on a new device.'), findsOneWidget);
    await close(tester);
  });
}
