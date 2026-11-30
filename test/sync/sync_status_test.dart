import 'package:coinbree/sync/sync_status.dart';
import 'package:flutter_test/flutter_test.dart';

SyncFacts facts({
  bool linked = true,
  bool runtimeReady = true,
  bool networkFailed = false,
  int connectedDevices = 1,
  int applied = 10,
  int total = 10,
  int outbox = 0,
  bool updateNeeded = false,
  bool clockWarning = false,
  int undecryptable = 0,
}) => SyncFacts(
  linked: linked,
  runtimeReady: runtimeReady,
  networkFailed: networkFailed,
  connectedDevices: connectedDevices,
  applied: applied,
  total: total,
  outbox: outbox,
  updateNeeded: updateNeeded,
  clockWarning: clockWarning,
  undecryptable: undecryptable,
);

SyncState stateOf(SyncFacts f) => statusFrom(f).state;

SyncStatus status(
  SyncState state, {
  int devices = 0,
  int applied = 0,
  int total = 0,
  bool clockWarning = false,
  int undecryptable = 0,
}) => SyncStatus(
  state: state,
  devices: devices,
  applied: applied,
  total: total,
  clockWarning: clockWarning,
  undecryptable: undecryptable,
);

void main() {
  test('one test per state', () {
    expect(stateOf(facts(linked: false)), SyncState.notLinked);
    expect(stateOf(facts(runtimeReady: false)), SyncState.starting);
    expect(
      stateOf(facts(networkFailed: true, connectedDevices: 0)),
      SyncState.offline,
    );
    expect(stateOf(facts(connectedDevices: 0)), SyncState.searching);
    expect(stateOf(facts(applied: 1, total: 2)), SyncState.receiving);
    expect(stateOf(facts()), SyncState.inSync);
    expect(stateOf(facts(updateNeeded: true)), SyncState.updateNeeded);
  });

  test('not linked wins over everything', () {
    expect(
      stateOf(
        facts(
          linked: false,
          updateNeeded: true,
          runtimeReady: false,
          networkFailed: true,
          connectedDevices: 0,
        ),
      ),
      SyncState.notLinked,
    );
  });

  test('an update is asked for even while connected', () {
    expect(
      stateOf(facts(updateNeeded: true, connectedDevices: 2)),
      SyncState.updateNeeded,
    );
  });

  test('a failed network with a connected device is not offline', () {
    expect(stateOf(facts(networkFailed: true)), SyncState.inSync);
    expect(
      stateOf(facts(networkFailed: true, applied: 1, total: 5)),
      SyncState.receiving,
    );
  });

  test('receiving until everything known is applied', () {
    expect(stateOf(facts(applied: 1240, total: 5000)), SyncState.receiving);
    expect(stateOf(facts(applied: 5000, total: 5000)), SyncState.inSync);
  });

  test('pending outbox rows do not change the state', () {
    expect(stateOf(facts(outbox: 3)), SyncState.inSync);
  });

  test('statusFrom carries the counts and warnings', () {
    expect(
      statusFrom(
        facts(
          connectedDevices: 2,
          applied: 3,
          total: 4,
          clockWarning: true,
          undecryptable: 5,
        ),
      ),
      status(
        SyncState.receiving,
        devices: 2,
        applied: 3,
        total: 4,
        clockWarning: true,
        undecryptable: 5,
      ),
    );
    expect(facts(), facts());
    expect(facts().hashCode, facts().hashCode);
    expect(
      status(SyncState.inSync, devices: 1).hashCode,
      status(SyncState.inSync, devices: 1).hashCode,
    );
  });

  test('texts', () {
    expect(
      statusText(status(SyncState.inSync, devices: 1)),
      'In sync with 1 device',
    );
    expect(
      statusText(status(SyncState.inSync, devices: 2)),
      'In sync with 2 devices',
    );
    expect(
      statusText(status(SyncState.receiving, applied: 1240, total: 5000)),
      'Receiving 1,240 of 5,000',
    );
    expect(
      statusText(status(SyncState.offline)),
      'Offline. Changes are saved here and will sync later.',
    );
    expect(statusText(status(SyncState.searching)), 'Looking for your devices');
    expect(statusText(status(SyncState.starting)), 'Getting ready');
    expect(
      statusText(status(SyncState.updateNeeded)),
      'Update CoinBree on this device to keep syncing.',
    );
    expect(statusText(status(SyncState.notLinked)), '');
  });

  test('warnings', () {
    const clock =
        'One of your devices has its clock set far ahead. Its changes may '
        'replace newer ones.';
    expect(warningText(status(SyncState.inSync, clockWarning: true)), clock);
    expect(
      warningText(status(SyncState.inSync, undecryptable: 2)),
      '2 entries from another device could not be read and were skipped.',
    );
    expect(
      warningText(
        status(SyncState.inSync, clockWarning: true, undecryptable: 2),
      ),
      clock,
    );
    expect(warningText(status(SyncState.inSync)), isNull);
  });
}
