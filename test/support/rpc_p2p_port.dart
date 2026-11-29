import 'package:coinbree/sync/p2p_port.dart';
import 'package:flutter_pear/flutter_pear.dart';
// A test double may reach flutter_pear's internals; the app may not.
// ignore: implementation_imports
import 'package:flutter_pear/src/rpc.dart';
// ignore: implementation_imports
import 'package:flutter_pear/src/schema.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';

/// [P2pPort] over flutter_pear_test's in-memory fake worklet.
final class RpcP2pPort implements P2pPort {
  RpcP2pPort(this.worklet) : _rpc = PearRpc(worklet) {
    // Pear.start does this round trip before anything else.
    _attached = _rpc.call(PearMethod.attachInfo);
  }

  final FakeBareWorklet worklet;
  final PearRpc _rpc;
  late final Future<Object?> _attached;

  @override
  Future<PearKey> publicKey() async {
    await _attached;
    final result = await _rpc.call(PearMethod.swarmPublicKey) as Map;
    return PearKey.fromHex(result['publicKey'] as String);
  }

  @override
  Future<PearSwarm> join(
    PearKey topic, {
    bool announce = true,
    bool acceptUnannounced = true,
  }) async {
    await _attached;
    return PearSwarm.join(
      _rpc,
      topic,
      announce: announce,
      acceptUnannounced: acceptUnannounced,
    );
  }

  @override
  Future<void> refusePeer(PearKey remotePublicKey) async {
    await _attached;
    await _rpc.call(PearMethod.peerRefuse, {
      'peer': remotePublicKey.hex,
      'refused': true,
    });
  }

  @override
  Future<PearCore> openLog({String? name, PearKey? key}) async {
    await _attached;
    return PearStore(_rpc).get(name: name, key: key);
  }

  @override
  Future<void> dispose() => _rpc.dispose();
}
