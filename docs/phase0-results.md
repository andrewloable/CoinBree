# Phase 0 results

What the sync spike found on real devices. Devices are named by kind only (Android phone, iPhone,
iPad, Mac). No device names, serial numbers, network names, IP addresses or account names.

Results so far come from a Mac, an iPhone and the iOS Simulator, recorded on 2026-11-29 with
flutter_pear 0.4.14. The Android phone run is still to do; each section says what is missing.

## Starts on every platform

- **Mac:** starts and shows its public key. Start took 400 to 740 ms over eight runs. The
  runtime was already downloaded, so none was a first launch.
- **iOS Simulator:** starts and shows its public key in 315 to 405 ms.
- **iPhone:** starts and shows its public key in 3.4 to 3.8 s over four launches, the first
  one 3.8 s.
- **Android phone:** not run yet. The debug build succeeds (`flutter build apk --debug -t
  lib/spike/main_spike.dart`).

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

| Check | Mac | iPhone | iOS Simulator |
|---|---|---|---|
| `PRAGMA cipher` answers | `chacha20` | `chacha20` | `chacha20` |
| Row reads back with the right key | yes | yes | yes |
| A different key fails | "file is not a database" | "file is not a database" | "file is not a database" |
| File starts with the plain SQLite header | no | no | no |
| libsodium version, init time | 1.0.22, 16 ms | 1.0.22, 76 ms | 1.0.22, 8 ms |
| XChaCha20-Poly1305 round trip of 1,000 bytes | ok, 2 ms | ok, 3 ms | ok, 2 ms |
| One changed ciphertext byte rejected | yes | yes | yes |
| Argon2id hash, then verify (interactive limits) | 48 ms, then 47 ms | 52 ms, then 39 ms | 54 ms, then 44 ms |

All five native pieces build into one app on Android, iOS and macOS: flutter_pear,
SQLite3MultipleCiphers, libsodium, local_auth and flutter_secure_storage. They all work on the
iPhone. The Android phone result is still to do.

### Secure storage

- **iPhone and iOS Simulator:** write, read back `probe`, and read null after delete. Options:
  `first_unlock_this_device`, not synchronizable.
- **Mac, with the same options:** fails with `-34018` ("A required entitlement is not present").
  flutter_secure_storage uses the data protection keychain on macOS by default, and that needs a
  `keychain-access-groups` entitlement, which in turn needs a signing team.
- **Mac, with `usesDataProtectionKeychain: false` (the login keychain):** works (`probe`, then
  null).

Decided on 2026-11-29: CoinBree uses the login keychain on macOS (`docs/03-roadmap.md`,
Decisions).

### Storage folders

- **Mac:** flutter_pear keeps its store in `~/Library/Application Support/flutter_pear/pear-corestore`.
  That folder is shared by every flutter_pear app, not kept inside CoinBree's own folder
  (`~/Library/Application Support/tech.loable.coinbree`).
- **iPhone and iOS Simulator:** `flutter_pear/pear-corestore` is inside the app's own
  Application Support folder.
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

Still to do: on the Mac, a failed Touch ID followed by the password; on the Android phone, all
four states (biometric, a failed biometric followed by the PIN, no biometric but a screen lock,
and no screen lock); on the iPhone, no biometric enrolled but a passcode (only if you are willing
to remove Face ID for a moment).

## Pairs on one Wi-Fi

**iPhone and Mac, same Wi-Fi, 2026-11-29.** Both sides joined with the same key and wrote three
entries each. The Mac logged `hello ok` 5.7 s after its Join; the handshake itself took about
30 ms. All six entries appeared on both devices, each side learning the other's log. In five
more joins (the Mac quit and started again each time) all five connected, with `hello ok` 2.7,
3.7, 3.7, 4.6 and 11.8 s after Join and handshakes of 15 to 200 ms.

Still to do: the Android phone with the Mac, and the Android phone with the iPhone.

## Wrong key

Two devices were available, so this was run with two rather than three: the iPhone stayed on
key 1 while the Mac joined with a different key for a minute. The Mac logged no connection, no
`hello ok` and none of the iPhone's entries. A wrong proof on the same topic cannot be produced
by hand, because a different key also gives a different topic; the unit test `a device with a
different key is rejected` covers it.

## Dead connection

With `Silent` on, the Mac opened the connection and sent nothing. The iPhone logged `no hello in
5 s, closed` after 5,038 ms. With `Silent` off, the next start got `hello ok` on the first new
connection, about 4 s after start, and the logs flowed again.

## Phone scans desktop

**iPhone, 2026-11-29.** The Mac generated a key and showed it as a QR code; a fresh iPhone
scanned it and joined with nothing typed ("Key scanned", then "joined"). When the Mac joined, both
logged `hello ok` 1.2 s later (handshakes of 4 and 26 ms) and each learned the other's log.

Camera permission: refused once with Don't Allow, the spike logged "Camera permission refused" and
kept running. Later scans while the permission was still off reported
`CameraAccessDeniedWithoutPrompt`, which the spike showed as "Camera not available": the real
scanner must treat both codes as a refused permission. Turning the camera on in the iOS Settings
app restarts the app, as iOS does whenever a permission changes.

Two new devices: a fresh iPhone scanned a link code from the Mac and showed "That device is new
too. Set up one of them first, then link the other."

The spike was run on the iPhone as a profile build from here on: a debug build stops working as
soon as the connection to the Mac's terminal drops, and cannot be reopened from the home screen.
A profile build started in 116 to 314 ms.

Still to do: the Android phone.

## Desktop shows, phone scans (same Wi-Fi)

**iPhone and a fresh Mac, 2026-11-29.** The Mac showed a link code; the iPhone, which held a key,
scanned it. In both successful rounds the link connection arrived **on the link swarm** (the
Mac announcing, the iPhone dialling only), so one announcing side and one dial-only side do
connect.

| Round | Scan to key on the Mac | Key to `hello ok` |
|---|---|---|
| 1 | 1.2 s | 2.3 s |
| 2 | 0.9 s (5.0 s after the code was shown) | 2.0 s |

An earlier attempt counted 72 s from showing the code only because the iPhone had no key yet when
the code appeared. Still to do: the Android phone, and a third iPhone round.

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

On one Wi-Fi a window of 16 already reaches the ceiling. On mobile data a window of 64 was
fastest. Chosen window: 64.

Decision: the best mobile-data time for all 5,040 entries was 21.5 s, well under 120 s, so
flutter_pear needs no ranged read before Phase 3. Still to do: the Android phone.

## Offline catch-up

**iPhone and Mac, 2026-11-29**, two devices rather than three. The two synced once; the iPhone
then left the key while the Mac wrote five entries. When the iPhone joined again, `hello ok`
came 4.3 s later and all five entries had arrived 4.5 s after Join. Still to do: with the
Android phone writing as well.

## Sync after backgrounding

**iPhone: sync stops about 20 s after the app goes to the background, and everything missed
arrives within seconds of its return.** With the iPhone and the Mac syncing, the spike was sent
to the background by opening the Settings app (through Xcode's device tool) while the Mac wrote
an entry every 10 s for three minutes. Entries kept arriving for 13 s; flutter_pear suspended the
swarm 21 s after the app went to the background, which matches its 20-second linger. When the
spike was brought back after 3 min 10 s it started afresh (iOS had ended it in the meantime),
logged `hello ok` 6.8 s later, and all 14 entries written while it was away arrived within 0.2
s of that. Still to do: the Android phone.

## Pairs across two networks

**iPhone on mobile data, Mac on home Wi-Fi, 2026-11-29.** Of five joins (the Mac quit and
started again each time) four reached `hello ok`, 24.2, 12.9, 13.7 and 9.4 s after Join; the
first did not connect within the 75 s it was given. Three entries written on each side arrived
on the other.

Pairs that could not connect: none of the pairs tried failed outright; one join of five did not
connect within 75 s. Still to do: the arrangements with the Android phone.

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

Still to do: the Android phone.
