import 'package:flutter_pear/flutter_pear.dart';

/// Everything CoinBree asks of the peer-to-peer network. The real form is
/// PearP2pPort; tests use RpcP2pPort over flutter_pear_test's fake.
abstract interface class P2pPort {
  /// This device's 32-byte public key: the remotePublicKey others see.
  Future<PearKey> publicKey();

  /// Joins [topic]; connections arrive on the returned swarm.
  ///
  /// With [acceptUnannounced] a connection can arrive filed under the wrong
  /// topic, so the topic proves nothing: the handshake decides who the peer
  /// is.
  Future<PearSwarm> join(
    PearKey topic, {
    bool announce = true,
    bool acceptUnannounced = true,
  });

  /// Closes any connection to [remotePublicKey] and keeps it out.
  Future<void> refusePeer(PearKey remotePublicKey);

  /// Opens this device's own log by [name], or another device's by [key].
  Future<PearCore> openLog({String? name, PearKey? key});

  /// Stops the network runtime.
  Future<void> dispose();
}
