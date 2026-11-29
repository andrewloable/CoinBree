import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_pear/flutter_pear.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/rpc_p2p_port.dart';

const wait = Duration(seconds: 2);

void main() {
  late FakeSwarmHub hub;
  late List<RpcP2pPort> ports;

  RpcP2pPort port() {
    final p = RpcP2pPort(FakeBareWorklet(hub: hub));
    ports.add(p);
    return p;
  }

  setUp(() {
    hub = FakeSwarmHub();
    ports = [];
  });

  tearDown(() async {
    for (final p in ports) {
      await p.dispose();
    }
  });

  /// Joins both ports to [topic] and returns each side's first connection.
  Future<(PearConnection, PearConnection)> connect(
    RpcP2pPort a,
    RpcP2pPort b,
    String topic,
  ) async {
    final t = PearCrypto.unsafeTopicFromString(topic);
    final swarmA = await a.join(t);
    final firstA = swarmA.connections.first;
    final swarmB = await b.join(t);
    final firstB = swarmB.connections.first;
    return (await firstA.timeout(wait), await firstB.timeout(wait));
  }

  test('two ports on one topic get a connection each', () async {
    final (ca, cb) = await connect(port(), port(), 'topic-1');
    expect(ca, isNotNull);
    expect(cb, isNotNull);
  });

  test('the remote public key is the other side\'s public key', () async {
    final a = port();
    final b = port();
    final (ca, cb) = await connect(a, b, 'topic-2');
    expect(ca.remotePublicKey, await b.publicKey());
    expect(cb.remotePublicKey, await a.publicKey());
  });

  test('bytes written on one side arrive on the other', () async {
    final (ca, cb) = await connect(port(), port(), 'topic-3');
    final got = cb.data.first;
    await ca.write(Uint8List.fromList([1, 2, 3]));
    expect(await got.timeout(wait), [1, 2, 3]);
  });

  test('ports on different topics get no connection', () async {
    final a = port();
    final b = port();
    final swarmA = await a.join(PearCrypto.unsafeTopicFromString('topic-4a'));
    final firstA = swarmA.connections.first;
    await b.join(PearCrypto.unsafeTopicFromString('topic-4b'));
    await expectLater(
      firstA.timeout(const Duration(milliseconds: 300)),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('a log written by one port is read by the other', () async {
    final a = port();
    final b = port();
    final (ca, cb) = await connect(a, b, 'topic-5');
    final logA = await a.openLog(name: 'log-5');
    await logA.append([
      Uint8List.fromList([1]),
      Uint8List.fromList([2, 2]),
    ]);
    final logB = await b.openLog(key: logA.key);
    await logA.replicate(ca);
    await logB.replicate(cb);
    if (logB.length < 2) {
      await logB.updates.firstWhere((n) => n >= 2).timeout(wait);
    }
    expect(logB.length, 2);
    expect(await logB.get(0), [1]);
    expect(await logB.get(1), [2, 2]);
  });

  test('refusePeer closes the connection', () async {
    final a = port();
    final b = port();
    final (ca, _) = await connect(a, b, 'topic-6');
    final closed = Completer<void>();
    ca.data.listen((_) {}, onDone: closed.complete);
    await a.refusePeer(await b.publicKey());
    await closed.future.timeout(wait);
  });

  test('publicKey is 32 bytes and stable', () async {
    final a = port();
    final k1 = await a.publicKey();
    final k2 = await a.publicKey();
    expect(k1.bytes.length, 32);
    expect(k1, k2);
  });
}
