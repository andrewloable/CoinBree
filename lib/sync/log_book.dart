import 'package:flutter_pear/flutter_pear.dart';

import 'p2p_port.dart';

/// Every log this device has open: its own, and each other device's that it
/// copies. Each is opened once and kept.
final class LogBook {
  LogBook(this.port);

  final P2pPort port;
  PearCore? _own;
  final _opening = <String, Future<PearCore>>{};
  final _open = <String, PearCore>{};

  Future<PearCore> openOwn(String name) async {
    final own = _own ??= await port.openLog(name: name);
    _open[own.key.hex] = own;
    _opening[own.key.hex] = Future.value(own);
    return own;
  }

  /// The own log's key as lower-case hex: this device's ID.
  String get ownId {
    final own = _own;
    if (own == null) throw StateError('openOwn has not been called');
    return own.key.hex;
  }

  /// The log of [deviceId], opened on first use. Two calls at once for one ID
  /// share one open.
  Future<PearCore> open(String deviceId) => _opening[deviceId] ??= port
      .openLog(key: PearKey.fromHex(deviceId))
      .then((log) => _open[deviceId] = log);

  Iterable<PearCore> get all => _open.values;

  Future<void> close() async {
    for (final log in _open.values) {
      await log.close();
    }
    _open.clear();
    _opening.clear();
    _own = null;
  }
}
