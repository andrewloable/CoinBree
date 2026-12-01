# Phase 0 results

What the sync spike found on real devices. Devices are named by kind only (Android phone, iPhone,
iPad, Mac). No device names, serial numbers, network names, IP addresses or account names.

Results come from a Mac, an iPhone, an Android 13 phone and the iOS Simulator, recorded on
2026-11-29 with flutter_pear 0.4.14. Where a section still lacks a device, it says so.

## Starts on every platform

- **Mac:** starts and shows its public key. Start took 400 to 740 ms over eight runs. The
  runtime was already downloaded, so none was a first launch.
- **iOS Simulator:** starts and shows its public key in 315 to 405 ms.
- **iPhone:** starts and shows its public key in 3.4 to 3.8 s over four launches, the first
  one 3.8 s.
- **Android phone:** starts and shows its public key in 2.3 to 2.9 s over three launches (debug
  build, `flutter build apk --debug -t lib/spike/main_spike.dart`).

Installing on the iPhone first failed with `ApplicationVerificationFailed`: the signing team is
a free Apple account, which allows only three of its apps on a phone at once. Removing one
other app fixed it.

Seen on the Mac: when the spike is killed by a signal, its flutter_pear worker process (`bare`)
keeps running with no parent. Three idle workers were left behind this way and had to be
stopped by hand.

## Second copy on a Mac

The test put Finder in front, then started a second copy from the program file inside the
built `.app`. The second copy exited at once with code 0, and the first CoinBree window came to
the front.

Calling `NSRunningApplication.activate` from the second copy was not enough: macOS ignores
activation requests from an app that is not itself active. The native side now also opens the
running app's bundle through `NSWorkspace.openApplication`, which brings it forward the way a
Dock click does.

## Encrypted database and libsodium

| Check | Mac | iPhone | Android phone | iOS Simulator |
|---|---|---|---|---|
| `PRAGMA cipher` answers | `chacha20` | `chacha20` | `chacha20` | `chacha20` |
| Row reads back with the right key | yes | yes | yes | yes |
| A different key fails | "file is not a database" | "file is not a database" | "file is not a database" | "file is not a database" |
| File starts with the plain SQLite header | no | no | no | no |
| libsodium version, init time | 1.0.22, 16 ms | 1.0.22, 76 ms | 1.0.22, 44 ms | 1.0.22, 8 ms |
| XChaCha20-Poly1305 round trip of 1,000 bytes | ok, 2 ms | ok, 3 ms | ok, 19 ms | ok, 2 ms |
| One changed ciphertext byte rejected | yes | yes | yes | yes |
| Argon2id hash, then verify (interactive limits) | 48 ms, then 47 ms | 52 ms, then 39 ms | 383 ms, then 346 ms | 54 ms, then 44 ms |

All five native pieces build into one app on Android, iOS and macOS: flutter_pear,
SQLite3MultipleCiphers, libsodium, local_auth and flutter_secure_storage. They all work on the
iPhone and the Android phone. The Android figures come from a debug build, so its timings are
slower than a release build's would be.

### Secure storage

- **iPhone and iOS Simulator:** write, read back `probe`, and read null after delete. Options:
  `first_unlock_this_device`, not synchronizable.
- **Android phone:** write, read back `probe`, and read null after delete.
- **Mac, with the same options:** fails with `-34018` ("A required entitlement is not present").
  flutter_secure_storage uses the data protection keychain on macOS by default, and that needs a
  `keychain-access-groups` entitlement, which in turn needs a signing team.
- **Mac, with `usesDataProtectionKeychain: false` (the login keychain):** works (`probe`, then
  null).

Decided on 2026-11-29: CoinBree uses the login keychain on macOS (`docs/03-roadmap.md`,
Decisions).

### Storage folders

- **Mac:** since flutter_pear 0.4.15 the store is in CoinBree's own folder,
  `~/Library/Application Support/tech.loable.coinbree/flutter_pear/pear-corestore`. Before that
  it was `~/Library/Application Support/flutter_pear/pear-corestore`, shared by every flutter_pear
  app; that folder now holds only the shared `bare` runtime cache (and an old store that is no
  longer used).
- **iPhone and iOS Simulator:** `flutter_pear/pear-corestore` is inside the app's own
  Application Support folder.
- **Android phone:** `pear-corestore` is inside the app's own `files` folder, which Android
  backup leaves out because CoinBree does not allow backup.
- **iPhone and iOS Simulator, backup flags:** both the `flutter_pear` folder and the Application
  Support folder report "excluded from backup: false". Nothing is excluded by default, so
  CoinBree must set the flag itself (it does, at start-up, from Phase 1 on).

## Device unlock

| | Mac (Touch ID) | iPhone (Face ID) | iOS Simulator |
|---|---|---|---|
| `isDeviceSupported` | true | true | true |
| `canCheckBiometrics` | true | true | true |
| `getAvailableBiometrics` | fingerprint | face | none |
| `authenticate`, biometric used | true | true | waits on a prompt; no result |
| `authenticate`, biometric cancelled | not tried | `LocalAuthException userCanceled` | |
| `authenticate`, passcode instead of the biometric | not tried | true | |
| `authenticate`, a refused finger, then the password | true | | |

**Android phone**, in each of the four states:

| State | `isDeviceSupported` | `getAvailableBiometrics` | `authenticate` |
|---|---|---|---|
| Fingerprint enrolled, fingerprint used | true | weak, strong | true |
| Fingerprint enrolled, a refused finger, then the PIN | true | weak, strong | true |
| No fingerprint, a PIN screen lock | true | none | true (PIN) |
| No screen lock | false | none | `LocalAuthException noCredentialsSet` |

`canCheckBiometrics` was true in every state, even with nothing enrolled, so CoinBree must decide
from `isDeviceSupported` and `getAvailableBiometrics`, not from it. With no screen lock the app
lock has no device unlock to use and must offer its own password.

In short: biometrics work on the Mac (Touch ID), the iPhone (Face ID) and the Android phone
(fingerprint), and on each the device's own password, passcode or PIN works as the fallback.

Not tried: on the iPhone, no biometric enrolled but a passcode (it means removing Face ID).

## Pairs on one Wi-Fi

**iPhone and Mac, same Wi-Fi, 2026-11-29.** Both sides joined with the same key and wrote three
entries each. The Mac logged `hello ok` 5.7 s after its Join; the handshake itself took about
30 ms. All six entries appeared on both devices, each side learning the other's log. In five
more joins (the Mac quit and started again each time) all five connected, with `hello ok` 2.7,
3.7, 3.7, 4.6 and 11.8 s after Join and handshakes of 15 to 200 ms.

**Android phone and Mac, same Wi-Fi.** The Android phone stayed joined while the Mac joined five
times (quitting in between): five of five connected, `hello ok` 5.0, 4.2, 4.4, 12.3 and 4.9 s
after the Mac's Join, handshakes of 36 to 122 ms. Three entries written on each side per round
appeared on the other.

**Android phone and iPhone, same Wi-Fi.** Five of five joins connected (the Android phone quit and
started again each time), `hello ok` 4.9, 4.5, 13.4, 4.5 and 4.5 s after the Android phone's Join,
handshakes of 26 to 103 ms. The six entries of the first round appeared on both.

## Wrong key

The Mac and the iPhone joined on key 1 and each wrote three entries; the Android phone joined at
the same time with its own key 2. After three and a half minutes the Mac and the iPhone each
showed all six entries, and the Android phone had logged no connection, no `hello ok` and no
entry of either. (An earlier run with two devices, the Mac on a different key for a minute, gave
the same.) A wrong proof on the same topic cannot be produced
by hand, because a different key also gives a different topic; the unit test `a device with a
different key is rejected` covers it.

## Dead connection

With `Silent` on, the Mac opened the connection and sent nothing. The iPhone logged `no hello in
5 s, closed` after 5,038 ms. With `Silent` off, the next start got `hello ok` on the first new
connection, about 4 s after start, and the logs flowed again.

The same with the Android phone silent and the Mac joined: the Mac logged `no hello in 5 s,
closed` after 5,020 and 5,035 ms on two connections. Started again without Silent, the Android
phone got `hello ok` on its first new connection, 14.7 s after it was started, and the six
entries the Mac had written arrived.

## Phone scans desktop

**iPhone, 2026-11-29.** The Mac generated a key and showed it as a QR code; a fresh iPhone
scanned it and joined with nothing typed ("Key scanned", then "joined"). When the Mac joined, both
logged `hello ok` 1.2 s later (handshakes of 4 and 26 ms) and each learned the other's log.

Camera permission: refused once with Don't Allow, the spike logged "Camera permission refused" and
kept running. Later scans while the permission was still off reported
`CameraAccessDeniedWithoutPrompt`, which the spike showed as "Camera not available": the real
scanner must treat both codes as a refused permission. Turning the camera on in the iOS Settings
app restarts the app, as iOS does whenever a permission changes.

**Android phone.** A fresh Android phone scanned the Mac's key QR and joined with nothing typed:
`hello ok` from the Mac 4.3 s after "Key scanned". Camera permission refused twice with Don't
allow, then a third Scan, which Android no longer asks about: each time the spike logged "Camera
permission refused" and kept running.

Two new devices: a fresh iPhone, and later a fresh Android phone, scanned a link code from a fresh
Mac and showed "That device is new too. Set up one of them first, then link the other."

The spike was run on the iPhone as a profile build from here on: a debug build stops working as
soon as the connection to the Mac's terminal drops, and cannot be reopened from the home screen.
A profile build started in 116 to 314 ms.

## Desktop shows, phone scans (same Wi-Fi)

**iPhone and a fresh Mac, 2026-11-29.** The Mac showed a link code; the iPhone, which held a key,
scanned it. In both successful rounds the link connection arrived **on the link swarm** (the
Mac announcing, the iPhone dialling only), so one announcing side and one dial-only side do
connect.

| Round | Scan to key on the Mac | Key to `hello ok` |
|---|---|---|
| 1 | 1.2 s | 2.3 s |
| 2 | 0.9 s (5.0 s after the code was shown) | 2.0 s |
| 3 | 0.8 s | 1.9 s |

An earlier attempt counted 72 s from showing the code only because the iPhone had no key yet when
the code appeared.

**Android phone and a fresh Mac.** Every link connection arrived on the link swarm.

| Round | Scan to key on the Mac | Key to `hello ok` |
|---|---|---|
| 1 | 1.4 s | 2.1 s |
| 2 | 3.1 s | 3.8 s |
| 3 | 2.4 s | 4.2 s |

## First sync speed

The Mac wrote 40 entries of 500 operations (one entry is 168,463 bytes; 344 to 934 ms for all
40) and 5,000 single entries (133 to 137 ms), 5,040 entries and 8,497,825 bytes in all. A phone
on the same key then read the Mac's log from the first entry with a window of reads in flight.
Each run used a fresh key, so no entry was already on the phone.

| Device | Network | Window | Entries | Failures | Seconds | Entries per second |
|---|---|---|---|---|---|---|
| iPhone | same Wi-Fi as the Mac | 1 | 5,040 | 0 | 64.9 | 77.6 |
| iPhone | same Wi-Fi as the Mac | 16 | 5,040 | 0 | 4.5 | 1,107.9 |
| iPhone | same Wi-Fi as the Mac | 64 | 5,040 | 0 | 4.9 | 1,037.0 |
| iPhone | same Wi-Fi as the Mac | 256 | 5,040 | 0 | 4.7 | 1,079.2 |
| iPhone | mobile data, Mac on Wi-Fi | 16 | 5,040 | 0 | 36.3 | 138.7 |
| iPhone | mobile data, Mac on Wi-Fi | 64 | 5,040 | 0 | 21.5 | 234.2 |
| iPhone | mobile data, Mac on Wi-Fi | 256 | 5,040 | 0 | 30.5 | 165.3 |
| Android phone | same Wi-Fi as the Mac | 1 | 5,040 | 0 | 113.2 | 44.5 |
| Android phone | same Wi-Fi as the Mac | 16 | 5,040 | 0 | 29.5 | 171.0 |
| Android phone | same Wi-Fi as the Mac | 64 | 5,040 | 0 | 20.7 | 243.8 |
| Android phone | same Wi-Fi as the Mac | 256 | 5,040 | 0 | 19.8 | 254.3 |
| Android phone | mobile data, Mac on Wi-Fi | 16 | 5,040 | 0 | 121.9 | 41.4 |
| Android phone | mobile data, Mac on Wi-Fi | 64 | 5,040 | 0 | 36.0 | 140.0 |
| Android phone | mobile data, Mac on Wi-Fi | 256 | 5,040 | 0 | 54.7 | 92.2 |

The Android phone ran a debug build, which is slower than a release build. Its first window-16 read
over Wi-Fi stopped after 46 entries because the phone's screen locked and the app was paused; the
read was repeated with the screen on. Over mobile data, two runs in which the phone joined before
the Mac were dropped: in one the Mac's 200 s ran out, in the other no connection came at all, as
under Pairs across two networks. The mobile-data reads above had the Mac join first. An earlier
window-16 read over mobile data with the phone first read 5,024 entries with 16 failures in 148.8
s.

On one Wi-Fi a window of 16 already reaches the ceiling on the iPhone; the Android phone needs 64.
On mobile data a window of 64 was fastest on both phones. Chosen window: 64.

Decision: the best mobile-data time for all 5,040 entries was 21.5 s, well under 120 s, so
flutter_pear needs no ranged read before Phase 3. The Android phone's best mobile-data time, 36.0 s,
is also well under 120 s.

## Offline catch-up

**iPhone and Mac, 2026-11-29**, two devices rather than three. The two synced once; the iPhone
then left the key while the Mac wrote five entries. When the iPhone joined again, `hello ok`
came 4.3 s later and all five entries had arrived 4.5 s after Join.

**All three devices.** The Mac, the Android phone and the iPhone synced once on one key. With the
iPhone's app closed, the Android phone and the Mac wrote five entries each. When the iPhone joined
again, all ten arrived, the last 4.9 s after Join.

**Again on flutter_pear 0.4.15, 2026-12-01**, Mac, Android phone and iPhone on one Wi-Fi, started
from empty stores and synced once. With the iPhone's app closed, the Android phone and the Mac
wrote five entries each. When the iPhone joined, all ten arrived, the last 5.4 s after Join. A
freshly installed iPhone app first has to be allowed to find devices on the local network; until
then it cannot reach the other two on the same Wi-Fi.

## Entries passed on by another device

**iOS Simulator, Mac and iPhone on one key, 2026-11-29.** The Simulator stood in for the third
device. It wrote five entries; once the Mac showed all five, the Simulator's app was stopped. The
iPhone then joined: its only connection was the Mac (`hello ok` 3.9 s after Join), and all five of
the Simulator's entries arrived within 0.1 s of that. A device's entries reach another device
through a third that holds them, with the writer offline.

**Android phone as the writer.** With the iPhone's app closed, the Android phone wrote five
entries; once the Mac showed them, the Android phone's app was closed. The iPhone joined: its one
connection was the Mac (`hello ok` from macOS), and all five Android entries arrived. So yes:
the Mac served the Android phone's entries while that phone was off.

**Again on flutter_pear 0.4.15, 2026-12-01.** Same steps: with the Android phone's app closed, the
iPhone joined, its only connection was the Mac (`hello ok` 13.2 s after Join), and the Android
phone's five entries arrived within 0.15 s of it.

## Entry not available yet

**Seen on the Android phone, 2026-11-30, without being set up on purpose.** During the
backgrounding runs, the phone learned while suspended that the Mac's log had grown, but could not
read the new entries. After the Mac quit, nothing connected held them: the phone logged `<log> #3:
not available yet` every 25 s or so (the read waits 10 s, then 15 s before the next try). In the
next run, on the same phone, that old log kept reporting `not available yet` while the entries of
the new run's log arrived every 10 s. So an entry that no connected device holds is shown as not
available yet, and the other logs keep arriving.

It was not produced by hand on purpose: in the deliberate runs, a device that learned another log's
length had read its entries within the same second.

**Produced on purpose on flutter_pear 0.4.15, 2026-12-01.** With the Mac running, the Android phone
wrote three entries and its app was stopped the moment the Mac logged the connection. On the
second try the Mac had read two of the three and knew of the third. Then only the Mac and the
iPhone were opened, the Mac writing an entry every 5 s. The Mac logged `<log> #21: not available
yet` every 25 s; the iPhone, which learned that log's length from the Mac, logged the same for
#21; meanwhile the iPhone received the Mac's four new entries and the Android entries the Mac
held. The missing entry stalled nothing else.

## Phone closed all day

Not run. The owner chose on 2026-12-01 not to run long tests (see "Long tests" in the roadmap's
Decisions). Catching up after a shorter absence is shown under Offline catch-up and Sync after
backgrounding.

## Sync after backgrounding

**iPhone: sync stops about 20 s after the app goes to the background, and everything missed
arrives within seconds of its return.** With the iPhone and the Mac syncing, the spike was sent
to the background by opening the Settings app (through Xcode's device tool) while the Mac wrote
an entry every 10 s for three minutes. Entries kept arriving for 13 s; flutter_pear suspended the
swarm 21 s after the app went to the background, which matches its 20-second linger. When the
spike was brought back after 3 min 10 s it started afresh (iOS had ended it in the meantime),
logged `hello ok` 6.8 s later, and all 14 entries written while it was away arrived within 0.2
s of that.

**Android phone: sync stops about 20 s after the app goes to the background, and after its return
it did not reliably come back.** Same set-up with the Mac on one Wi-Fi (debug build, the screen kept
awake, the app sent away with the Home key, brought back after 3 min 10 s). Each run started from
cleared spike data.

| Run | Rejoin the topic on resume (`SPIKE_REJOIN`) | Sync stopped after Home | After return |
|---|---|---|---|
| 1 | no | 20.6 s | no `hello ok` and no missed entry in 40 s |
| 2 | no | 20.2 s | no `hello ok` and no missed entry in 90 s |
| 3 | yes | 20.1 s | rejoined 3 s after return, no connection in 60 s |
| 4 | yes | 20.9 s | `hello ok` 15.9 s after return; all 19 missed entries within 1 s of it |

Unlike on the iPhone, Android keeps the app's process, so on return flutter_pear resumes the same
worklet instead of starting afresh. While suspended, the phone still learned that the Mac's log had
grown, but no working connection came back. Leaving the topic and joining it again in the same
process helped once in two runs; in run 4 the rejoin did not finish while the app was in the
background. A fresh start of the app connects within seconds every time. Followed up in the bug
"on Android, sync does not come back after the app returns from the background".

**Fixed with flutter_pear 0.4.15 (checked 2026-12-01), with no rejoin in the app.** flutter_pear
now suspends and resumes Hyperswarm itself. Same steps, the Mac writing an entry every 10 s, the
phone in the background for three minutes, Android phone and Mac on the same Wi-Fi:

| Run | Back in front | `hello ok` | Entries written while away |
|---|---|---|---|
| 1 | 16:07:06 | 16:07:07.98, about 1 s later | all 16 by 16:07:08.98 |
| 2 | 17:22:31 | 17:22:34.32, about 3 s later | all arrived at once, then the live ones |

The spike's rejoin setting is no longer needed.

The iPhone still catches up on 0.4.15: with the Mac writing every 10 s, another app was brought to
the front for two minutes; the spike's swarm suspended 22 s later (the 20 s linger), and after the
return `hello ok` came 2.1 s later and every entry written meanwhile arrived.

## Pairs across two networks

**iPhone on mobile data, Mac on home Wi-Fi, 2026-11-29.** Of five joins (the Mac quit and
started again each time) four reached `hello ok`, 24.2, 12.9, 13.7 and 9.4 s after Join; the
first did not connect within the 75 s it was given. Three entries written on each side arrived
on the other.

All on 2026-11-29; each join was given 75 s. In each arrangement the first device named stayed
joined and the second quit and joined again five times.

| Arrangement | Connected | Seconds from Join to `hello ok` |
|---|---|---|
| Mac on home Wi-Fi, iPhone on mobile data | 4 of 5 | 24.2, 12.9, 13.7, 9.4 |
| Mac on home Wi-Fi, Android phone on mobile data | 5 of 5 | 18.2, 20.6, 16.5, 29.2, 14.9 |
| iPhone on home Wi-Fi, Android phone on mobile data | 3 of 5 | 15.9, 10.9, 18.6 |
| iPhone on mobile data, Android phone on home Wi-Fi | 2 of 5 | 54.0, 44.0 |
| Both phones on mobile data, the same carrier | 0 of 5 | |

Where a pair connected, the entries written on each side arrived on the other. The iPhone's own
log confirms it stayed joined, without suspending, through the runs with it on mobile data.

Pairs that could not connect:

- **Both phones on mobile data with the same carrier: none of five joins connected.** Two phones
  behind the carrier's network do not reach each other directly. Two phones that are both away
  from home can only sync through a device that both can reach, such as the Mac at home.
- **A phone on mobile data that joined first, then the Mac:** when the Android phone on mobile
  data joined before the Mac, the Mac joining about 30 s later got no connection in two minutes.
  The other way round (the Mac first) connected five times in five. The device on mobile data is
  reached when it is the one that dials.
- Between a phone on mobile data and a phone at home, two or three joins in five connected, and
  those that did took up to 54 s.

`swarm failed: no peer connection within the join timeout` appears on a device that has found no
peer 30 s after Join. In flutter_pear 0.4.14 that only reports the state; the swarm stays on the
topic and connects when a peer arrives later.

## Desktop shows, phone scans (two networks)

**A fresh Mac on home Wi-Fi showed a link code; the iPhone, holding the key, was on mobile data,
2026-11-29.** Every scan that reached the Mac linked it, each time through the link swarm:

| Round | Scan to key on the Mac | Result |
|---|---|---|
| 1 | 11.6 s | linked |
| 2 | 19.4 s | linked |
| 3 | 13.6 s | linked, then `hello ok` |
| 4 | | no scan before the Mac's window closed (not a failure of the link) |
| 5 | 35.2 s | linked, then `hello ok` |

Found on the way: after round 1 the iPhone scanned the same, already used code again. The Mac it
belonged to was by then on the sync topic; the link flow claimed that connection by its public
key, the link handshake failed because the Mac answered with the sync key, and the iPhone refused
the Mac. The real link flow must forget a link code once it has been used, and must not refuse a
peer because a link handshake failed.

**A fresh Mac on home Wi-Fi and the Android phone, holding a key, on mobile data.** The camera
scan was already shown to work on both phones, so in these five rounds the spike was handed the
code's text instead (the `SPIKE_SCAN` setting), with no camera. Every round linked:

| Round | Code handed over to key on the Mac | Then `hello ok` |
|---|---|---|
| 1 | 24 s | not within 40 s |
| 2 | 24 s | at 46 s |
| 3 | 21 s | not within 40 s |
| 4 | 24 s | at 62 s |
| 5 | 16 s | at 55 s |

These times include the phone app's start (about 2.5 s) and its Join.

## iOS backup of P2P storage

**No: flutter_pear's storage on an iPhone is not excluded from backup by default.** After the
spike had joined, `Storage folders` reported "excluded from backup: false" for both the
`flutter_pear` folder and the application support folder (iPhone and iOS Simulator). CoinBree
sets the flag on its own data folder at every start (Phase 1), and the Phase 1 device check read
the flag back as set on an iPhone. flutter_pear's own folder still has to be flagged the same way
when sync arrives in Phase 3.

## Sync with no internet

**Not done.** It needs a home network whose internet connection is cut (a router with its uplink
unplugged), which could not be arranged for this run; on 2026-11-30 the owner chose to leave it
to the Phase 3 device check with the real app.

## Two flutter_pear apps on one Mac

**The spike works beside another flutter_pear app only if it starts first: started second, it
cannot open its store.** The other app was flutter_pear's own example app, joined to a topic of
its own; the spike synced with the Android phone. 2026-11-30.

| Order | The spike | The other app |
|---|---|---|
| Other app first, then the spike | shows its public key (340 ms), then `PearStorageException(STORAGE_UNAVAILABLE)` on opening its log; never joins or syncs | keeps running, worklet attached |
| The spike first, then the other app | joins and syncs with the Android phone; entries arrive | starts, worklet attached |

After both runs the spike's own log still had the length it was given (2 entries). The cause is the
shared store folder under Storage folders above: on a Mac every flutter_pear app opens the same
`flutter_pear/pear-corestore`, and the first one holds it. Followed up in the bug "on a Mac,
CoinBree cannot sync while another flutter_pear app is running".

**Fixed with flutter_pear 0.4.15 (checked 2026-12-01): each app now has a store of its own.** The
same two orders were run again on the Mac, the spike on its own with a new key:

| Order | The spike | The other app |
|---|---|---|
| Other app first, then the spike | opens its own log and joins; no `STORAGE_UNAVAILABLE` | keeps running, worklet attached |
| The spike first, then the other app | opens its own log and joins | starts, worklet attached, no storage error |

With no partner device running the spike reported no peer connection after joining, as expected.
Syncing with a phone beside another flutter_pear app was then checked too: with the other app
running first, the spike joined, reached `hello ok` with the Android phone and its new entries
arrived there, the other app kept running with no error, and the spike's own log kept every entry
it had and grew by the ones written.

One more finding on the way: when a desktop app is killed (not quit), its `bare` runtime keeps
running and holds the app's store, so the next start fails with `STORAGE_UNAVAILABLE` until that
process ends. Reported to flutter_pear.

