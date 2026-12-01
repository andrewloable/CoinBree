import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:coinbree/sync/handshake.dart';
import 'package:coinbree/sync/key_derivation.dart';
import 'package:coinbree/sync/link_guest.dart';
import 'package:coinbree/sync/peer_channel.dart';
import 'package:coinbree/sync/sync_key.dart';
import 'package:flutter_pear/flutter_pear.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/rpc_p2p_port.dart';

const wait = Duration(seconds: 3);
const short = Duration(milliseconds: 300);

void main() {
  late FakeSwarmHub hub;
  late List<RpcP2pPort> ports;
  late RpcP2pPort guestPort;
  late List<GuestEvent> events;
  late Completer<void> done;
  final key = SyncKey.generate(Random(7));

  RpcP2pPort port() {
    final p = RpcP2pPort(FakeBareWorklet(hub: hub));
    ports.add(p);
    return p;
  }

  setUp(() {
    hub = FakeSwarmHub();
    ports = [];
    guestPort = port();
    events = [];
    done = Completer();
  });
  tearDown(() async {
    for (final p in ports) {
      await p.dispose();
    }
  });

  LinkGuest guest({
    Duration lifetime = const Duration(minutes: 2),
    Duration keyWait = const Duration(seconds: 10),
    Random? random,
    Future<RpcP2pPort> Function()? factory,
  }) => LinkGuest(
    portFactory: factory ?? () async => guestPort,
    deviceName: 'New Mac',
    random: random,
    lifetime: lifetime,
    keyWait: keyWait,
    helloTimeout: const Duration(milliseconds: 300),
  );

  Future<GuestShowing> showing(LinkGuest g) async {
    g.start().listen(events.add, onDone: done.complete);
    while (events.whereType<GuestShowing>().isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return events.whereType<GuestShowing>().single;
  }

  /// A device that joins the link topic and, when it knows the code, proves
  /// it. Returns its channel, or null when no connection came.
  Future<PeerChannel?> sender(
    Uint8List linkCode, {
    Uint8List? authCode,
    String name = 'Phone',
  }) async {
    final p = port();
    final swarm = await p.join(PearKey(deriveTopic(linkCode)));
    final PearConnection c;
    try {
      // Only a connection to the guest counts: earlier senders may still be
      // on the topic.
      final guestKey = await guestPort.publicKey();
      c = await swarm.connections
          .firstWhere((c) => c.remotePublicKey == guestKey)
          .timeout(short);
    } on TimeoutException {
      return null;
    }
    final channel = PeerChannel(c);
    await runHandshake(
      channel: channel,
      authKey: deriveAuthKey(authCode ?? linkCode),
      ownPublicKey: await p.publicKey(),
      deviceId: '',
      deviceName: name,
    );
    return channel;
  }

  Future<void> sendKey(PeerChannel c, String text) =>
      c.send({'t': 'key', 'key': text});

  Future<bool> closes(PeerChannel c) async {
    try {
      await c.next().timeout(wait);
      return false;
    } on ChannelClosed {
      return true;
    }
  }

  test('the events start with preparing, then showing', () async {
    final started = DateTime.now();
    final s = await showing(guest());
    expect(events.first, isA<GuestPreparing>());
    expect(s.payload.linkCode, hasLength(16));
    expect(s.payload.publicKey, (await guestPort.publicKey()).bytes);
    final off = s.expiresAt.difference(started) - const Duration(minutes: 2);
    expect(off.inSeconds.abs(), lessThan(2));
  });

  test('a device that proves the link code and sends a valid key links the '
      'guest', () async {
    final s = await showing(guest());
    final c = (await sender(s.payload.linkCode))!;
    await sendKey(c, key.compact);
    await done.future.timeout(wait);
    final linked = events.last as GuestLinked;
    expect((linked.key, linked.linkedBy), (key, 'Phone'));
  });

  test(
    'the guest leaves the link topic, and a code cannot be used twice',
    () async {
      final g = guest();
      final s = await showing(g);
      await sendKey((await sender(s.payload.linkCode))!, key.compact);
      await done.future.timeout(wait);
      final second = await sender(s.payload.linkCode);
      if (second != null) expect(await closes(second), isTrue);
      expect(events.whereType<GuestLinked>(), hasLength(1));
    },
  );

  test('a device that does not know the link code is refused', () async {
    final s = await showing(guest());
    final c = (await sender(s.payload.linkCode, authCode: Uint8List(16)))!;
    await sendKey(c, key.compact);
    await Future<void>.delayed(short);
    expect(events.last, isA<GuestShowing>());
    expect(await closes(c), isTrue);
  });

  test('a key message with an invalid key is ignored', () async {
    final s = await showing(guest());
    final bad = (await sender(s.payload.linkCode))!;
    final text = key.compact;
    await sendKey(
      bad,
      '${text.substring(0, 5)}${text[5] == 'A' ? 'B' : 'A'}'
      '${text.substring(6)}',
    );
    expect(await closes(bad), isTrue);
    expect(events.last, isA<GuestShowing>());
    await sendKey((await sender(s.payload.linkCode))!, key.compact);
    await done.future.timeout(wait);
    expect(events.last, isA<GuestLinked>());
  });

  test('a message of another type is ignored', () async {
    final s = await showing(guest());
    final c = (await sender(s.payload.linkCode))!;
    await c.send({'t': 'devices', 'ids': <String>[]});
    expect(await closes(c), isTrue);
    expect(events.last, isA<GuestShowing>());
  });

  test('a peer that sends nothing is dropped after the wait', () async {
    final s = await showing(guest(keyWait: const Duration(milliseconds: 100)));
    final c = (await sender(s.payload.linkCode))!;
    expect(await closes(c), isTrue);
    expect(events.last, isA<GuestShowing>());
  });

  test('the code expires', () async {
    final s = await showing(guest(lifetime: const Duration(milliseconds: 200)));
    await done.future.timeout(wait);
    expect(events.last, isA<GuestExpired>());
    expect(await sender(s.payload.linkCode), isNull);
  });

  test('cancel stops quietly', () async {
    final g = guest();
    final s = await showing(g);
    await g.cancel();
    await done.future.timeout(wait);
    expect(events.last, isA<GuestShowing>());
    expect(await sender(s.payload.linkCode), isNull);
  });

  test('a port that fails to start gives GuestFailed', () async {
    final g = guest(factory: () async => throw StateError('no runtime'));
    g.start().listen(events.add, onDone: done.complete);
    await done.future.timeout(wait);
    expect(events.map((e) => e.runtimeType), [GuestPreparing, GuestFailed]);
  });

  test('the started port is exposed and not disposed after linking', () async {
    final g = guest();
    final s = await showing(g);
    expect(identical(g.port, guestPort), isTrue);
    await sendKey((await sender(s.payload.linkCode))!, key.compact);
    await done.future.timeout(wait);
    expect((await guestPort.publicKey()).bytes, hasLength(32));
  });

  test('the link code comes from the given random', () async {
    final a = await showing(guest(random: Random(5)));
    events.clear();
    done = Completer();
    guestPort = port();
    final b = await showing(guest(random: Random(5)));
    expect(a.payload.linkCode, b.payload.linkCode);
  });
}
