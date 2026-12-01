import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_pear/flutter_pear.dart';
import 'package:sodium/sodium.dart';

import '../data/app_database.dart';
import '../data/row_store.dart';
import '../data/settings_store.dart';
import '../security/log_cipher.dart';
import 'device_registry.dart';
import 'handshake.dart';
import 'hello_timeout_policy.dart';
import 'hlc.dart';
import 'key_derivation.dart';
import 'log_book.dart';
import 'log_reader.dart';
import 'outbox_pump.dart';
import 'p2p_port.dart';
import 'peer_channel.dart';
import 'peer_session.dart';
import 'snapshot.dart';
import 'sync_key.dart';
import 'sync_key_store.dart';
import 'sync_status.dart';

enum LinkResult { linked, alreadyLinked, needsConfirmation }

/// The setting that keeps this device's ID while it is linked, so that a
/// save made while the engine is not running still goes to the outbox.
const ownDeviceIdSetting = 'own_device_id';

/// Runs sync: the own log, the outbox, the topic, a session per trusted
/// device, and the reading of every known log. Until a key is stored it
/// starts nothing: no runtime, no log, no network.
final class SyncEngine {
  SyncEngine({
    required this.db,
    required this.store,
    required this.clock,
    required this.keys,
    required this.portFactory,
    required this.sodium,
    required this.deviceName,
    required this.platform,
    required this.nowMs,
    this.retry = const Duration(seconds: 15),
    this.helloTimeout = const Duration(seconds: 5),
    this.readTimeout = const Duration(seconds: 30),
    this.disposePort = true,
  });

  final AppDatabase db;
  final RowStore store;
  final HlcClock clock;
  final SyncKeyStore keys;
  final Future<P2pPort> Function() portFactory;
  final Future<Sodium> Function() sodium;
  final String deviceName;
  final String platform;
  final int Function() nowMs;
  final Duration retry;
  final Duration helloTimeout;
  final Duration readTimeout;

  /// False when the port factory hands out a port the caller keeps.
  final bool disposePort;

  final _status = ValueNotifier(statusFrom(_notLinked));
  ValueListenable<SyncStatus> get status => _status;

  P2pPort? _port;
  P2pPort? _adopted;

  /// A port that is already running (the one a link code was shown on), used
  /// by the next start instead of starting the runtime again.
  void adoptPort(P2pPort port) => _adopted = port;
  P2pPort? get port => _port;
  String? _deviceId;
  String? get deviceId => _deviceId;

  LogCipher? _cipher;
  LogBook? _book;
  DeviceRegistry? _devices;
  OutboxPump? _pump;
  LogReader? _reader;
  PearSwarm? _swarm;
  PearKey? _ownPublicKey;
  Uint8List? _authKey;
  final _policy = HelloTimeoutPolicy();
  final _subs = <StreamSubscription<Object?>>[];
  final _watched = <String>{};
  final _sessions = <String, PeerSession>{};
  final _claims = <String, StreamController<PearConnection>>{};
  final _progress = <String, (int, int)>{};
  Timer? _retryTimer;
  var _stopped = false;
  var _linked = false, _runtimeReady = false, _networkFailed = false;
  var _updateNeeded = false, _clockWarning = false, _undecryptable = 0;
  var _reading = false, _readAgain = false;

  /// This device's own log, for tests that write to it directly.
  @visibleForTesting
  PearCore? get ownLog => _deviceId == null
      ? null
      : _book?.all.firstWhere((l) => l.key.hex == _deviceId);

  Future<void> start() async {
    _stopped = false;
    final key = await keys.read();
    if (key == null) {
      _linked = false;
      await _refresh();
      return;
    }
    _linked = true;
    _runtimeReady = false;
    await _refresh();
    final port = _port = _adopted ?? await portFactory();
    _adopted = null;
    final cipher = _cipher = LogCipher(
      await sodium(),
      deriveDataKey(key.bytes),
    );
    _authKey = deriveAuthKey(key.bytes);
    final book = _book = LogBook(port);
    final own = await book.openOwn(deriveLogName(key.bytes));
    final id = _deviceId = book.ownId;
    store.deviceId = id;
    await SettingsStore(db).set(ownDeviceIdSetting, id);
    final devices = _devices = DeviceRegistry(db, store);
    await devices.registerSelf(id: id, name: deviceName, platform: platform);
    _pump = OutboxPump(db: db, cipher: cipher, append: (e) => own.append([e]));
    _reader = LogReader(
      db: db,
      store: store,
      cipher: cipher,
      clock: clock,
      readTimeout: readTimeout,
    );
    await writeSnapshotIfNeeded(
      db: db,
      store: store,
      cipher: cipher,
      ownLogLength: own.length,
      append: own.append,
    );
    await flush();
    _ownPublicKey = await port.publicKey();
    // Joined once and kept for as long as the engine runs.
    final swarm = _swarm = await port.join(PearKey(deriveTopic(key.bytes)));
    _subs
      ..add(swarm.connections.listen((c) => unawaited(_onConnection(c))))
      ..add(
        swarm.state.listen((s) {
          _networkFailed = s.state == PearSwarmState.failed;
          unawaited(_refresh());
        }),
      );
    _runtimeReady = true;
    await _refresh();
    _requestRead();
  }

  Future<void> _keyTail = Future.value();

  /// Key changes run one at a time: a second call waits for the first.
  Future<T> _oneAtATime<T>(Future<T> Function() body) {
    final run = _keyTail.then((_) => body());
    _keyTail = run.then((_) {}, onError: (Object _) {});
    return run;
  }

  /// The key to show when the user adds a device. The first time, the key is
  /// created quietly and sync starts.
  Future<SyncKey> keyForAddingDevice() => _oneAtATime(() async {
    final had = await keys.read();
    if (had != null) return had;
    final key = await keys.create();
    await start();
    return key;
  });

  /// Links this device to [key]. A device linked to another set is moved
  /// only with [confirmMove]: its own rows are kept and merged into the new
  /// set, and it stops syncing with the old one.
  Future<LinkResult> link(SyncKey key, {bool confirmMove = false}) =>
      _oneAtATime(() async {
        final had = await keys.read();
        if (had == null) {
          await keys.replace(key);
          await start();
          return LinkResult.linked;
        }
        if (had == key) return LinkResult.alreadyLinked;
        if (!confirmMove) return LinkResult.needsConfirmation;
        await _switchKey(key);
        return LinkResult.linked;
      });

  /// A new key, to cut off a lost device. This device starts a new log with
  /// a snapshot; the other devices are linked to the new key again.
  Future<void> createNewKey() => _oneAtATime(() async {
    if (await keys.read() == null) {
      throw StateError('this device has no sync key');
    }
    await _switchKey(SyncKey.generate());
  });

  /// A new key means a new log and a new device ID. The old device rows are
  /// retired under the old ID; the new log's snapshot carries them.
  Future<void> _switchKey(SyncKey key) async {
    final oldId = _deviceId;
    await stop();
    store.deviceId = oldId;
    try {
      await DeviceRegistry(db, store).forgetAll();
    } finally {
      // A new key means a new log and a new ID; start sets them.
      store.deviceId = null;
      await SettingsStore(db).set(ownDeviceIdSetting, null);
    }
    await keys.replace(key);
    await start();
  }

  /// Appends what is in the outbox to the own log. Called after every save.
  Future<void> flush() async {
    final pump = _pump;
    if (pump == null) return;
    try {
      await pump.flush();
    } finally {
      await _refresh();
    }
  }

  /// While a claim is open, connections from [remotePublicKey] go to the
  /// returned stream instead of the sync handshake (a device being linked).
  Stream<PearConnection> claimConnectionsFrom(PearKey remotePublicKey) =>
      (_claims[remotePublicKey.hex] ??= StreamController()).stream;

  void releaseClaim(PearKey remotePublicKey) =>
      unawaited(_claims.remove(remotePublicKey.hex)?.close());

  Future<void> _onConnection(PearConnection c) async {
    final claim = _claims[c.remotePublicKey.hex];
    if (claim != null) {
      claim.add(c);
      return;
    }
    final port = _port, book = _book, devices = _devices;
    if (port == null || book == null || devices == null || _stopped) return;
    final channel = PeerChannel(c);
    final ok = await admit(
      port: port,
      channel: channel,
      policy: _policy,
      authKey: _authKey!,
      ownPublicKey: _ownPublicKey!,
      deviceId: book.ownId,
      deviceName: deviceName,
      timeout: helloTimeout,
    );
    if (ok == null) return;
    final id = ok.remoteDeviceId;
    // A device that is only being linked has no ID yet.
    if (_stopped || !isDeviceId(id) || _sessions.containsKey(id)) {
      await channel.close();
      return;
    }
    // The slot is taken before any await, so a second connection from the
    // same device admitted at the same moment is closed above.
    final session = _sessions[id] = PeerSession(
      channel: channel,
      remoteDeviceId: id,
      logs: book,
      devices: devices,
      nowMs: nowMs,
      onChanged: _requestRead,
    );
    final added = await devices.addKnown([id], selfId: book.ownId);
    if (added > 0) {
      for (final other in _sessions.values) {
        if (other != session) unawaited(other.announce());
      }
    }
    await _refresh();
    _requestRead();
    unawaited(
      session.run().catchError((Object _) {}).whenComplete(() {
        if (_sessions[id] == session) _sessions.remove(id);
        unawaited(_refresh());
      }),
    );
  }

  void _requestRead() {
    if (_stopped || _reader == null) return;
    if (_reading) {
      _readAgain = true;
      return;
    }
    _reading = true;
    unawaited(_readLoop());
  }

  Future<void> _readLoop() async {
    try {
      do {
        _readAgain = false;
        await _readOnce();
      } while (_readAgain && !_stopped);
    } finally {
      _reading = false;
    }
  }

  Future<void> _readOnce() async {
    final book = _book, devices = _devices, reader = _reader;
    if (book == null || devices == null || reader == null) return;
    var unavailable = false;
    try {
      for (final id in await devices.knownIds()) {
        if (_stopped) return;
        final log = await book.open(id);
        _watch(id, log);
        final o = await reader.catchUp(
          id,
          _CoreSource(log),
          onProgress: (applied, length) {
            _progress[id] = (applied, length);
            unawaited(_refresh());
          },
        );
        _progress[id] = (o.applied, o.length);
        _undecryptable += o.undecryptable;
        if (o.updateNeeded) _updateNeeded = true;
        if (o.clockWarning) _clockWarning = true;
        if (o.unavailable) unavailable = true;
      }
    } on Object {
      // Stopped underneath, or a store error: try again later.
      unavailable = true;
    }
    if (unavailable && !_stopped) {
      _retryTimer?.cancel();
      _retryTimer = Timer(retry, _requestRead);
    }
    await _refresh();
  }

  /// A log that grows is read again; its new length shows as progress.
  void _watch(String id, PearCore log) {
    if (!_watched.add(id)) return;
    _subs.add(
      log.updates.listen((length) {
        final (applied, _) = _progress[id] ?? (0, 0);
        _progress[id] = (applied, length);
        unawaited(_refresh());
        _requestRead();
      }),
    );
  }

  Future<void> _refresh() async {
    if (_stopped && !_linked) return;
    var applied = 0, total = 0;
    for (final (a, l) in _progress.values) {
      applied += a;
      total += l;
    }
    final outbox = _linked && !_stopped ? await store.outboxCount() : 0;
    _status.value = statusFrom(
      SyncFacts(
        linked: _linked,
        runtimeReady: _runtimeReady,
        networkFailed: _networkFailed,
        connectedDevices: _sessions.length,
        applied: applied,
        total: total,
        outbox: outbox,
        updateNeeded: _updateNeeded,
        clockWarning: _clockWarning,
        undecryptable: _undecryptable,
      ),
    );
  }

  Future<void> stop() async {
    _stopped = true;
    _runtimeReady = false;
    _retryTimer?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    _watched.clear();
    for (final s in _sessions.values.toList()) {
      await s.close();
    }
    _sessions.clear();
    for (final c in _claims.values) {
      await c.close();
    }
    _claims.clear();
    await _swarm?.leave();
    _swarm = null;
    await _book?.close();
    _book = null;
    _pump = null;
    _reader = null;
    // store.deviceId stays: the device is still linked, and a save made
    // while the engine is stopped must still go to the outbox.
    _deviceId = null;
    _cipher?.dispose();
    _cipher = null;
    _progress.clear();
    if (disposePort) await _port?.dispose();
    _port = null;
    final had = _linked;
    _linked = false;
    if (had) _status.value = statusFrom(_notLinked);
  }
}

const _notLinked = SyncFacts(
  linked: false,
  runtimeReady: false,
  networkFailed: false,
  connectedDevices: 0,
  applied: 0,
  total: 0,
  outbox: 0,
  updateNeeded: false,
  clockWarning: false,
  undecryptable: 0,
);

final class _CoreSource implements LogSource {
  _CoreSource(this.core);
  final PearCore core;

  @override
  int get length => core.length;

  @override
  Future<Uint8List> get(int index) => core.get(index);
}
