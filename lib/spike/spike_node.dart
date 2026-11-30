import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_pear/flutter_pear.dart';
import 'package:path_provider/path_provider.dart';

import '../sync/handshake.dart';
import '../sync/hello_timeout_policy.dart';
import '../sync/key_derivation.dart';
import '../sync/p2p_port.dart';
import '../sync/pear_p2p_port.dart';
import '../sync/peer_channel.dart';
import '../sync/sync_key.dart';
import 'spike_bench.dart';
import 'spike_link.dart';
import 'spike_logs.dart';
import 'spike_options.dart';

/// The spike's state: runtime, key, connections and log lines. Never puts
/// the sync key in a log line.
class SpikeNode extends ChangeNotifier {
  final lines = <String>[];
  final accepted = <PeerChannel>[];
  final _policy = HelloTimeoutPolicy();
  P2pPort? port;
  PearKey? publicKey;
  SyncKey? key;
  PearSwarm? swarm;
  SpikeLogs? logs;
  SpikeBench? bench;
  late final link = SpikeLink(this);
  bool silent = false;

  /// Whether the normal reader reads other devices' logs.
  bool readOthers = true;
  static final _logFile = getApplicationSupportDirectory().then((d) {
    final f = File('${d.path}/coinbree-spike/spike.log');
    f.parent.createSync(recursive: true);
    return f;
  });

  static String get platformName => switch (defaultTargetPlatform) {
    TargetPlatform.android => 'Android',
    TargetPlatform.iOS => 'iOS',
    TargetPlatform.macOS => 'macOS',
    TargetPlatform.windows => 'Windows',
    TargetPlatform.linux => 'Linux',
    TargetPlatform.fuchsia => 'Fuchsia',
  };

  void log(String text) {
    final t = DateTime.now().toIso8601String().substring(11, 23);
    final line = '$t $text';
    lines.add(line);
    debugPrint('[spike] $line');
    // The lines are also kept in a file, so a run whose terminal connection
    // dropped can be read afterwards. No line ever holds the sync key.
    {
      _logFile.then(
        (f) => f.writeAsStringSync('$line\n', mode: FileMode.append),
      );
    }
    notifyListeners();
  }

  Future<void> start() async {
    log('Getting ready');
    final seen = {
      ...Platform.environment.keys.where((k) => k.startsWith('SPIKE_')),
      ...spikeFileSettings,
    };
    log('launch settings: ${seen.isEmpty ? 'none' : seen.join(', ')}');
    final w = Stopwatch()..start();
    try {
      final p = PearP2pPort(await Pear.start());
      port = p;
      publicKey = await p.publicKey();
      log(
        'public key ${publicKey!.hex.substring(0, 8)}, '
        'started in ${w.elapsedMilliseconds} ms',
      );
    } catch (e) {
      log('start failed: $e');
    }
  }

  void setKey(String text) {
    try {
      key = SyncKey.parse(text);
      log('Key set');
    } on FormatException {
      key = null;
      log('Key not valid');
    }
  }

  void generateKey() {
    key = SyncKey.generate();
    log('Key generated');
  }

  void setSilent(bool value) {
    silent = value;
    log(value ? 'Silent on' : 'Silent off');
  }

  Future<void> join() async {
    final k = key;
    final p = port;
    if (k == null || p == null) {
      log('Join needs a valid key and a started runtime');
      return;
    }
    if (swarm != null) {
      log('Already joined');
      return;
    }
    final dir = await getApplicationSupportDirectory();
    final l = SpikeLogs(
      p,
      k,
      File('${dir.path}/coinbree-spike/known_logs.json'),
      log,
      readOthers: readOthers,
    );
    await l.open();
    logs = l;
    bench = SpikeBench(l, log);
    await _joinSwarm(p, k);
    log('joined');
  }

  Future<void> _joinSwarm(P2pPort p, SyncKey k) async {
    final s = await p.join(PearKey(deriveTopic(k.bytes)));
    swarm = s;
    var wasSuspended = false;
    s.state.listen((st) {
      final why = st.error == null ? '' : ': ${st.error!.message}';
      log('swarm ${st.state.name}$why');
      final suspended = st.state == PearSwarmState.suspended;
      // SPIKE_REJOIN=true leaves the topic and joins it again once the
      // swarm comes back from a suspension.
      if (wasSuspended && !suspended && spikeFlag('SPIKE_REJOIN')) {
        unawaited(rejoin());
      }
      wasSuspended = suspended;
    });
    s.connections.listen((c) => unawaited(_onConnection(c, k)));
  }

  /// Leaves the topic and joins it again, keeping the logs.
  Future<void> rejoin() async {
    final s = swarm, k = key, p = port;
    if (s == null || k == null || p == null) return;
    log('resumed');
    swarm = null;
    await s.leave();
    await _joinSwarm(p, k);
    log('rejoined');
  }

  Future<void> _onConnection(PearConnection c, SyncKey k) async {
    if (link.claims(c)) {
      await link.handleLinkConnection(c, 'sync swarm');
      return;
    }
    final who = c.remotePublicKey.hex.substring(0, 8);
    log('connection from $who');
    final channel = PeerChannel(c);
    if (silent) {
      log('silent: not answering $who');
      return;
    }
    final w = Stopwatch()..start();
    HandshakeResult? outcome;
    final ok = await admit(
      port: port!,
      channel: channel,
      policy: _policy,
      authKey: deriveAuthKey(k.bytes),
      ownPublicKey: publicKey!,
      deviceId: publicKey!.hex,
      deviceName: platformName,
      onResult: (r) => outcome = r,
    );
    final ms = w.elapsedMilliseconds;
    if (ok != null) {
      accepted.add(channel);
      unawaited(logs!.addChannel(channel));
    }
    log(switch (outcome) {
      HandshakeAccepted(:final remoteName) =>
        'hello ok from $remoteName in $ms ms',
      HandshakeRejected() => 'refused: wrong key ($who, $ms ms)',
      HandshakeTimedOut() => 'no hello in 5 s, closed ($who, $ms ms)',
      null => '$who timed out twice, closed for now',
    });
  }

  Future<void> writeEntry() async {
    final l = logs;
    if (l == null) {
      log('Join first');
      return;
    }
    await l.writeEntry(platformName);
    notifyListeners();
  }
}
