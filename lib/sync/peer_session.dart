import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_pear/flutter_pear.dart';

import 'device_registry.dart';
import 'log_book.dart';
import 'peer_channel.dart';

/// The most device IDs one message may carry.
const maxDevicesPerMessage = 256;

/// What two devices do on one connection once the handshake has passed:
/// tell each other every device they know, and replicate every one of those
/// logs, so a device also passes on the changes of devices that are away.
final class PeerSession {
  PeerSession({
    required this.channel,
    required this.remoteDeviceId,
    required this.logs,
    required this.devices,
    required this.nowMs,
    required this.onChanged,
  });

  final PeerChannel channel;
  final String remoteDeviceId;
  final LogBook logs;
  final DeviceRegistry devices;
  final int Function() nowMs;
  final void Function() onChanged;

  final _replicated = <String>{};

  /// How many logs were replicated on this connection (each once).
  @visibleForTesting
  int get replicateCalls => _replicated.length;

  /// Ends, marking the device seen, when the connection closes, wherever the
  /// close is noticed. Errors that are not about the connection propagate.
  Future<void> run() async {
    await devices.addKnown([remoteDeviceId], selfId: logs.ownId);
    await devices.markSeen(remoteDeviceId, nowMs());
    try {
      await _announce();
      while (true) {
        await _handle(await channel.next());
      }
    } on ChannelClosed {
      // The session is over.
    } on PearConnectionException {
      // The connection dropped while sending or replicating.
    }
    await devices.markSeen(remoteDeviceId, nowMs());
  }

  /// Sends every device this one knows, and replicates every log not yet
  /// replicated on this connection. Does nothing once the connection closed.
  Future<void> announce() async {
    try {
      await _announce();
    } on PearConnectionException {
      // Closed: run ends on its own.
    }
  }

  Future<void> _announce() async {
    final ids = [logs.ownId, ...await devices.knownIds()];
    await channel.send({'t': 'devices', 'ids': ids});
    await _replicate(ids);
  }

  Future<void> _replicate(Iterable<String> ids) async {
    for (final id in ids) {
      if (!_replicated.add(id)) continue;
      final log = await logs.open(id);
      await log.replicate(channel.connection);
    }
  }

  Future<void> _handle(Map<String, Object?> m) async {
    final ids = m['ids'];
    if (m['t'] != 'devices' || ids is! List) return;
    if (ids.length > maxDevicesPerMessage) return;
    final valid = [
      for (final id in ids)
        if (id is String && isDeviceId(id)) id,
    ];
    final before = {...await devices.knownIds()};
    final added = await devices.addKnown(valid, selfId: logs.ownId);
    if (added == 0) return;
    await _replicate(valid.where((id) => !before.contains(id)));
    onChanged();
  }

  Future<void> close() => channel.close();
}
