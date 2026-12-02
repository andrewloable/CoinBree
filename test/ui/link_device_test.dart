import 'dart:async';
import 'dart:math';

import 'package:coinbree/security/secret_store.dart';
import 'package:coinbree/startup.dart';
import 'package:coinbree/sync/link_host.dart';
import 'package:coinbree/sync/p2p_port.dart';
import 'package:coinbree/sync/qr_payload.dart';
import 'package:coinbree/sync/sync_key.dart';
import 'package:coinbree/sync/sync_key_store.dart';
import 'package:coinbree/sync/sync_status.dart';
import 'package:coinbree/ui/app_scope.dart';
import 'package:coinbree/ui/sync/add_device_screen.dart';
import 'package:coinbree/ui/sync/link_device_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_pear/flutter_pear.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../support/memory_secret_store.dart';
import '../support/rpc_p2p_port.dart';
import '../support/test_app.dart';
import '../support/test_node.dart' hide settle, until;

/// A port that records whether it was disposed.
final class SpyPort implements P2pPort {
  SpyPort(this.inner);
  final P2pPort inner;
  var disposed = false;

  @override
  Future<PearKey> publicKey() => inner.publicKey();

  @override
  Future<PearSwarm> join(
    PearKey topic, {
    bool announce = true,
    bool acceptUnannounced = true,
  }) => inner.join(
    topic,
    announce: announce,
    acceptUnannounced: acceptUnannounced,
  );

  @override
  Future<void> refusePeer(PearKey remotePublicKey) =>
      inner.refusePeer(remotePublicKey);

  @override
  Future<PearCore> openLog({String? name, PearKey? key}) =>
      inner.openLog(name: name, key: key);

  @override
  Future<void> dispose() {
    disposed = true;
    return inner.dispose();
  }
}

int fixedNow() => DateTime.utc(2026, 11, 28, 12).millisecondsSinceEpoch;

void main() {
  late FakeSwarmHub hub;
  late AppServices s;
  late List<TestNode> others;
  late List<Object?> results;
  var factoryCalls = 0;
  Completer<void>? factoryGate;
  var factoryFails = false;

  setUp(() {
    hub = FakeSwarmHub();
    others = [];
    results = [];
    factoryCalls = 0;
    factoryGate = null;
    factoryFails = false;
  });

  Future<P2pPort> factory() async {
    factoryCalls++;
    if (factoryFails) throw StateError('no runtime');
    await factoryGate?.future;
    return SpyPort(RpcP2pPort(FakeBareWorklet(hub: hub)));
  }

  Future<void> services(WidgetTester tester) async {
    tester.view.physicalSize = const Size(600, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s = (await tester.runAsync(() => testServices(portFactory: factory)))!;
  }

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

  Future<void> waitFor(WidgetTester tester, bool Function() ok) async {
    for (var i = 0; i < 100 && !ok(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(ok(), isTrue);
  }

  bool shows(String text) => find.text(text).evaluate().isNotEmpty;

  /// A linked device on the hub, with one transaction.
  Future<TestNode> setUpOther(WidgetTester tester, SyncKey key) async {
    final n = (await tester.runAsync(
      () async => TestNode(hub, name: 'Phone', nowMs: fixedNow),
    ))!;
    others.add(n);
    await tester.runAsync(() async {
      await n.addTxn('from-phone');
      await n.engine.link(key);
    });
    return n;
  }

  Future<void> open(
    WidgetTester tester, {
    ScanForLink? scan,
    Duration? lifetime,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          services: s,
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () async => results.add(
                await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AppScope(
                      services: s,
                      child: LinkDeviceScreen(
                        scan: scan,
                        guestLifetime: lifetime,
                      ),
                    ),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
  }

  Future<SyncKey?> stored(WidgetTester tester) =>
      tester.runAsync(() => s.syncKeys.read()).then((k) => k);

  group('on a phone', () {
    void android() {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
    }

    testWidgets('scanning a key code links the device', (tester) async {
      android();
      await services(tester);
      final key = SyncKey.generate(Random(1));
      await setUpOther(tester, key);
      await open(tester, scan: (_) async => KeyPayload(key));
      await tester.tap(find.text('Scan a code'));
      await waitFor(tester, () => results.isNotEmpty);
      expect(results.single, isTrue);
      expect(await stored(tester), key);
      // The data then flows as in test/sync/sync_engine_keys_test.dart; here
      // the engine starts from a tap, on the test's fake clock.
      expect(s.engine.status.value.state, isNot(SyncState.notLinked));
      await close(tester);
    });

    testWidgets('scanning the link code of another new device explains it', (
      tester,
    ) async {
      android();
      await services(tester);
      final payload = LinkPayload(
        Uint8List.fromList(List.filled(16, 1)),
        Uint8List.fromList(List.filled(32, 2)),
      );
      await open(tester, scan: (_) async => payload);
      await tester.tap(find.text('Scan a code'));
      await settle(tester);
      expect(
        find.text(
          'That device is new too. Set up one of them first, then link the '
          'other.',
        ),
        findsOneWidget,
      );
      expect(await stored(tester), isNull);
      await close(tester);
    });
  });

  testWidgets('Scan a code is not offered on macOS', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await services(tester);
    await open(tester);
    expect(find.text('Link to my other device'), findsOneWidget);
    expect(find.text('Scan a code'), findsNothing);
    await close(tester);
  });

  testWidgets('Show a code says Getting ready first, then shows a code', (
    tester,
  ) async {
    await services(tester);
    factoryGate = Completer();
    await open(tester);
    await tester.tap(find.text('Show a code'));
    // The progress indicator never settles: pump frames instead.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Getting ready'), findsOneWidget);
    factoryGate!.complete();
    await waitFor(tester, () => find.byType(QrImageView).evaluate().isNotEmpty);
    expect(find.textContaining('Expires in'), findsOneWidget);
    await tester.pageBack();
    await settle(tester);
    await close(tester);
  });

  testWidgets('a shown code links when a linked device hands the key over', (
    tester,
  ) async {
    await services(tester);
    final key = SyncKey.generate(Random(2));
    await open(tester);
    await tester.tap(find.text('Show a code'));
    await waitFor(tester, () => find.byType(QrImageView).evaluate().isNotEmpty);
    final payload = QrPayload.parse(
      (tester.widget<QrImageView>(find.byType(QrImageView)).key!
              as ValueKey<String>)
          .value,
    ) as LinkPayload;
    // The linked device runs on the test's fake clock, like the guest it
    // talks to; its data reaching this device is shown by the engine tests.
    final host = LinkHost(
      keys: SyncKeyStore(
        MemorySecretStore()..values[syncKeyName] = key.compact,
      ),
      port: RpcP2pPort(FakeBareWorklet(hub: hub)),
      deviceId: 'b' * 64,
      deviceName: 'Phone',
    );
    final giving = host.give(payload);
    await waitFor(tester, () => shows('Linked by Phone.'));
    expect(await stored(tester), key);
    expect(factoryCalls, 1);
    await tester.pump();
    expect((await giving).result, GiveResult.sent);
    // The host's port lives on the fake clock; disposing it would wait on
    // frames. It goes with the hub.
    await close(tester);
  });

  testWidgets('a linked device that shows a code is asked before it is moved', (
    tester,
  ) async {
    await services(tester);
    final old = SyncKey.generate(Random(6));
    final other = SyncKey.generate(Random(7));
    await tester.runAsync(() => s.engine.link(old));
    expect(factoryCalls, 1);
    await open(tester);
    await tester.tap(find.text('Show a code'));
    await waitFor(tester, () => find.byType(QrImageView).evaluate().isNotEmpty);
    final payload = QrPayload.parse(
      (tester.widget<QrImageView>(find.byType(QrImageView)).key!
              as ValueKey<String>)
          .value,
    ) as LinkPayload;
    final host = LinkHost(
      keys: SyncKeyStore(
        MemorySecretStore()..values[syncKeyName] = other.compact,
      ),
      port: RpcP2pPort(FakeBareWorklet(hub: hub)),
      deviceId: 'b' * 64,
      deviceName: 'Phone',
    );
    unawaited(host.give(payload));
    await waitFor(tester, () => shows('Move it'));
    expect(factoryCalls, 1, reason: 'the code was shown on the running port');
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(await stored(tester), old);
    final port = s.engine.port;
    await tester.pageBack();
    await settle(tester);
    // Leaving did not take the engine's runtime with it.
    expect(identical(s.engine.port, port), isTrue);
    expect(await tester.runAsync(() => port!.publicKey()), isNotNull);
    await close(tester);
  });

  testWidgets('leaving a shown code keeps the running sync', (tester) async {
    await services(tester);
    await tester.runAsync(() => s.engine.link(SyncKey.generate(Random(8))));
    final port = s.engine.port! as SpyPort;
    await open(tester);
    await tester.tap(find.text('Show a code'));
    await waitFor(tester, () => find.byType(QrImageView).evaluate().isNotEmpty);
    await tester.pageBack();
    // Real time and frames, so the guest finishes leaving its topic.
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(port.disposed, isFalse);
    await close(tester);
  });

  testWidgets('an expired code offers a new one', (tester) async {
    await services(tester);
    await open(tester, lifetime: const Duration(milliseconds: 200));
    await tester.tap(find.text('Show a code'));
    await waitFor(tester, () => shows('That code has expired.'));
    expect(find.text('Show a new code'), findsOneWidget);
    await tester.pageBack();
    await settle(tester);
    await close(tester);
  });

  testWidgets('leaving the screen cancels the code', (tester) async {
    await services(tester);
    final key = SyncKey.generate(Random(3));
    final phone = await setUpOther(tester, key);
    await open(tester);
    await tester.tap(find.text('Show a code'));
    await waitFor(tester, () => find.byType(QrImageView).evaluate().isNotEmpty);
    final payload = QrPayload.parse(
      (tester.widget<QrImageView>(find.byType(QrImageView)).key!
              as ValueKey<String>)
          .value,
    ) as LinkPayload;
    await tester.pageBack();
    await settle(tester);
    final out = (await tester.runAsync(
      () => LinkHost(
        keys: phone.keys,
        port: phone.port,
        deviceId: phone.engine.deviceId!,
        deviceName: 'Phone',
        lifetime: const Duration(milliseconds: 300),
      ).give(payload),
    ))!;
    expect(out.result, GiveResult.timedOut);
    await close(tester);
  });

  group('typing the key', () {
    final key = SyncKey.generate(Random(4));

    Future<void> typeKey(WidgetTester tester, String text) async {
      await tester.tap(find.text('Type the key'));
      await settle(tester);
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
    }

    bool linkEnabled(WidgetTester tester) =>
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Link'))
            .onPressed !=
        null;

    testWidgets('a typed key with a typo is refused', (tester) async {
      await services(tester);
      await open(tester);
      final text = key.compact;
      await typeKey(
        tester,
        '${text.substring(0, 3)}${text[3] == 'A' ? 'B' : 'A'}${text.substring(4)}',
      );
      expect(linkEnabled(tester), isFalse);
      expect(
        find.text('That key is not valid. Check it for typing mistakes.'),
        findsOneWidget,
      );
      await close(tester);
    });

    testWidgets('a typed key is accepted in lower case with spaces', (
      tester,
    ) async {
      await services(tester);
      await open(tester);
      final spaced = [
        for (var i = 0; i < 28; i += 4) key.compact.substring(i, i + 4),
      ].join(' ').toLowerCase();
      await typeKey(tester, spaced);
      expect(linkEnabled(tester), isTrue);
      await close(tester);
    });

    testWidgets('a valid typed key links the device, and the same key again '
        'says so', (tester) async {
      await services(tester);
      await open(tester);
      await typeKey(tester, key.text);
      await tester.tap(find.widgetWithText(FilledButton, 'Link'));
      await waitFor(tester, () => results.isNotEmpty);
      expect(results.single, isTrue);
      expect(await stored(tester), key);
      results.clear();
      await tester.tap(find.text('open'));
      await settle(tester);
      await typeKey(tester, key.text);
      await tester.tap(find.widgetWithText(FilledButton, 'Link'));
      await waitFor(tester, () => shows('This device already uses that key.'));
      await tester.pageBack();
      await settle(tester);
      await close(tester);
    });

    testWidgets('a linked device is asked before it is moved', (tester) async {
      await services(tester);
      final old = SyncKey.generate(Random(5));
      await tester.runAsync(() => s.engine.link(old));
      await open(tester);
      await typeKey(tester, key.text);
      await tester.tap(find.widgetWithText(FilledButton, 'Link'));
      await waitFor(tester, () => shows('Move it'));
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(await stored(tester), old);
      await tester.tap(find.widgetWithText(FilledButton, 'Link'));
      await waitFor(tester, () => shows('Move it'));
      await tester.tap(find.text('Move it'));
      await waitFor(tester, () => results.isNotEmpty);
      expect(await stored(tester), key);
      await close(tester);
    });
  });

  testWidgets('a failed start says so', (tester) async {
    await services(tester);
    factoryFails = true;
    await open(tester);
    await tester.tap(find.text('Show a code'));
    await waitFor(
      tester,
      () => shows(
        'CoinBree could not get ready to connect. Check the internet '
        'connection and try again.',
      ),
    );
    await tester.pageBack();
    await settle(tester);
    await close(tester);
  });

  testWidgets('link choices explain themselves', (tester) async {
    await services(tester);
    await open(tester);
    for (final line in [
      'Show a code here and scan it with your other device.',
      'Type the 28-character key shown on your other device.',
    ]) {
      expect(find.text(line), findsOneWidget, reason: line);
    }
    expect(find.byType(Card), findsNWidgets(3), reason: 'scan, show, type');
    await close(tester);
  });
}
