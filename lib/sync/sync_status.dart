import 'package:intl/intl.dart';

enum SyncState {
  notLinked,
  starting,
  offline,
  searching,
  receiving,
  inSync,
  updateNeeded,
}

/// What the sync engine knows at a moment.
final class SyncFacts {
  const SyncFacts({
    required this.linked,
    required this.runtimeReady,
    required this.networkFailed,
    required this.connectedDevices,
    required this.applied,
    required this.total,
    required this.outbox,
    required this.updateNeeded,
    required this.clockWarning,
    required this.undecryptable,
  });

  final bool linked;
  final bool runtimeReady;
  final bool networkFailed;
  final int connectedDevices;

  /// Entries applied and entries known to exist, summed over all logs.
  final int applied;
  final int total;
  final int outbox;
  final bool updateNeeded;
  final bool clockWarning;
  final int undecryptable;

  Object get _key => (
    linked,
    runtimeReady,
    networkFailed,
    connectedDevices,
    applied,
    total,
    outbox,
    updateNeeded,
    clockWarning,
    undecryptable,
  );

  @override
  bool operator ==(Object other) => other is SyncFacts && other._key == _key;

  @override
  int get hashCode => _key.hashCode;
}

/// What the status line shows.
final class SyncStatus {
  const SyncStatus({
    required this.state,
    required this.devices,
    required this.applied,
    required this.total,
    required this.clockWarning,
    required this.undecryptable,
  });

  final SyncState state;
  final int devices;
  final int applied;
  final int total;
  final bool clockWarning;
  final int undecryptable;

  Object get _key =>
      (state, devices, applied, total, clockWarning, undecryptable);

  @override
  bool operator ==(Object other) => other is SyncStatus && other._key == _key;

  @override
  int get hashCode => _key.hashCode;
}

SyncStatus statusFrom(SyncFacts f) => SyncStatus(
  state: switch (f) {
    SyncFacts(linked: false) => SyncState.notLinked,
    SyncFacts(updateNeeded: true) => SyncState.updateNeeded,
    SyncFacts(runtimeReady: false) => SyncState.starting,
    SyncFacts(networkFailed: true, connectedDevices: 0) => SyncState.offline,
    SyncFacts(connectedDevices: 0) => SyncState.searching,
    _ when f.applied < f.total => SyncState.receiving,
    _ => SyncState.inSync,
  },
  devices: f.connectedDevices,
  applied: f.applied,
  total: f.total,
  clockWarning: f.clockWarning,
  undecryptable: f.undecryptable,
);

final _count = NumberFormat.decimalPattern('en_US');

String statusText(SyncStatus s) => switch (s.state) {
  SyncState.notLinked => '',
  SyncState.starting => 'Getting ready',
  SyncState.offline => 'Offline. Changes are saved here and will sync later.',
  SyncState.searching => 'Looking for your devices',
  SyncState.receiving =>
    'Receiving ${_count.format(s.applied)} of ${_count.format(s.total)}',
  SyncState.inSync =>
    'In sync with ${s.devices} device${s.devices == 1 ? '' : 's'}',
  SyncState.updateNeeded => 'Update CoinBree on this device to keep syncing.',
};

String? warningText(SyncStatus s) {
  if (s.clockWarning) {
    return 'One of your devices has its clock set far ahead. Its changes may '
        'replace newer ones.';
  }
  if (s.undecryptable > 0) {
    return '${s.undecryptable} entries from another device could not be read '
        'and were skipped.';
  }
  return null;
}
