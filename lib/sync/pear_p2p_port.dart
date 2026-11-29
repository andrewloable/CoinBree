import 'package:flutter_pear/flutter_pear.dart';

import 'p2p_port.dart';

/// [P2pPort] over a started [Pear]. One call each, no logic of its own.
final class PearP2pPort implements P2pPort {
  PearP2pPort(this._pear);

  final Pear _pear;

  @override
  Future<PearKey> publicKey() => _pear.publicKey();

  @override
  Future<PearSwarm> join(
    PearKey topic, {
    bool announce = true,
    bool acceptUnannounced = true,
  }) => _pear.join(
    topic,
    announce: announce,
    acceptUnannounced: acceptUnannounced,
  );

  @override
  Future<void> refusePeer(PearKey remotePublicKey) =>
      _pear.refusePeer(remotePublicKey);

  @override
  Future<PearCore> openLog({String? name, PearKey? key}) =>
      _pear.store.get(name: name, key: key);

  @override
  Future<void> dispose() => _pear.dispose();
}
