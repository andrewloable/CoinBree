import 'dart:convert';
import 'dart:typed_data';

import 'package:coinbree/sync/peer_channel.dart';
import 'package:flutter_pear/flutter_pear.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/rpc_p2p_port.dart';

const wait = Duration(seconds: 2);

void main() {
  late FakeSwarmHub hub;
  late List<RpcP2pPort> ports;
  var topicN = 0;

  setUp(() {
    hub = FakeSwarmHub();
    ports = [];
  });

  tearDown(() async {
    for (final p in ports) {
      await p.dispose();
    }
  });

  /// Two raw connections, A's and B's, over a fresh topic.
  Future<(PearConnection, PearConnection)> connect() async {
    final a = RpcP2pPort(FakeBareWorklet(hub: hub));
    final b = RpcP2pPort(FakeBareWorklet(hub: hub));
    ports.addAll([a, b]);
    final t = PearCrypto.unsafeTopicFromString('channel-${topicN++}');
    final swarmA = await a.join(t);
    final firstA = swarmA.connections.first;
    final swarmB = await b.join(t);
    final firstB = swarmB.connections.first;
    return (await firstA.timeout(wait), await firstB.timeout(wait));
  }

  Future<(PeerChannel, PeerChannel)> channels({int? maxBytesB}) async {
    final (ca, cb) = await connect();
    return (
      PeerChannel(ca),
      maxBytesB == null
          ? PeerChannel(cb)
          : PeerChannel(cb, maxBytes: maxBytesB),
    );
  }

  final closed = throwsA(isA<ChannelClosed>());

  test('a message sent on one side is the next message on the other', () async {
    final (a, b) = await channels();
    await a.send({'t': 'x', 'n': 1});
    expect(await b.next().timeout(wait), {'t': 'x', 'n': 1});
  });

  test('messages keep their order', () async {
    final (a, b) = await channels();
    for (var i = 0; i < 3; i++) {
      await a.send({'n': i});
    }
    for (var i = 0; i < 3; i++) {
      expect(await b.next().timeout(wait), {'n': i});
    }
  });

  test('next waits for a message', () async {
    final (a, b) = await channels();
    final got = b.next();
    await a.send({'n': 7});
    expect(await got.timeout(wait), {'n': 7});
  });

  test('a message that arrived before next was called is kept', () async {
    final (a, b) = await channels();
    await a.send({'n': 8});
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await b.next().timeout(wait), {'n': 8});
  });

  test('closing makes a waiting next fail', () async {
    final (_, b) = await channels();
    final got = expectLater(b.next().timeout(wait), closed);
    await b.close();
    await got;
  });

  test('the other side closing makes next fail', () async {
    final (a, b) = await channels();
    await a.close();
    await expectLater(b.next().timeout(wait), closed);
  });

  test(
    'queued messages are still delivered after the other side closes',
    () async {
      final (a, b) = await channels();
      await a.send({'n': 9});
      await a.close();
      expect(await b.next().timeout(wait), {'n': 9});
      await expectLater(b.next().timeout(wait), closed);
    },
  );

  test('an oversize frame closes the channel', () async {
    final (ca, cb) = await connect();
    final b = PeerChannel(cb, maxBytes: 16);
    final body = utf8.encode(jsonEncode({'s': 'x' * 92}));
    expect(body.length, 100);
    await ca.write(Uint8List.fromList([0, 0, 0, 100, ...body]));
    await expectLater(b.next().timeout(wait), closed);
  });

  test('raw garbage closes the channel', () async {
    final (ca, cb) = await connect();
    final b = PeerChannel(cb);
    await ca.write(Uint8List.fromList([0, 0, 0, 3, 0x61, 0x62, 0x63]));
    await expectLater(b.next().timeout(wait), closed);
  });

  test('two waiting next calls are an error', () async {
    final (_, b) = await channels();
    final first = expectLater(b.next(), closed);
    expect(() => b.next(), throwsStateError);
    await b.close();
    await first;
  });

  test('close twice is safe', () async {
    final (a, _) = await channels();
    await a.close();
    await a.close();
  });

  test('remotePublicKey is the connection\'s', () async {
    final (ca, _) = await connect();
    expect(PeerChannel(ca).remotePublicKey, ca.remotePublicKey);
  });
}
