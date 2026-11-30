# Phase 1 results

What the device check of Phase 1 found. Devices are named by kind only (Android phone, iPhone,
Mac). No device names, serial numbers, network names or account names.

Recorded on 2026-11-29. The check is automated: `integration_test/phase1_device_test.dart`
drives the real app on a device (`flutter test integration_test/phase1_device_test.dart -d
<device>`), starting from no data. The phones were an iPhone and an Android 13 phone (1080 x
2412).

## Record and keep track

**Passed on the Android phone, the iPhone and the Mac.** The test went through first run
(currency PHP, first account Cash), an expense in exactly four actions (+, the amount, the name
chip, Save), an income, a second account and a transfer, an edit (100.00 to 120.00), and a
delete followed by Undo. On each device Home showed what was entered: the total ₱630.00, Cash
₱330.00, Bank ₱300.00, income ₱1,000.00 and spending ₱370.00 for the month. On the Mac the
window is wide and the entry sheet is a dialog.

Seen on the way:

- On the Android phone the account form's Save sits below the open keyboard and is not built
  until the form is scrolled, so the test closes the keyboard and scrolls to it first.
- On the Mac the window once stayed black while start-up waited on a keychain prompt. Fixed: the
  window now shows "Opening CoinBree..." at once, with a hint about the keychain after 5 s.
- The Mac's login keychain asks for permission whenever a new debug build reads a key that an
  earlier build saved, because each debug build has a new signature. Development and test runs
  therefore start from a cleared key. A signed release build keeps one signature and is not
  affected.

## Keyboard-only entry on the Mac

Covered by the widget tests in `test/ui/entry_keyboard_test.dart` (Cmd+N, the amount, Tab, the
first letters of a name, Enter, Enter gives a saved expense). Not driven on the real Mac: on macOS
a text field receives Tab and Return as editing commands, which a test cannot send, and sending
real keystrokes through System Events needs an Accessibility permission this Mac did not offer.

## The database file

| | Mac | Android phone |
|---|---|---|
| First 16 bytes | random, not `SQLite format 3` | random, not `SQLite format 3` |
| Each name entered (Lunch, Salary, Bank, Cash) found in the data folder | 0 times | 0 times |

The Mac's file was read after the app quit; the Android phone's was copied out with `run-as`
after the run.

## Android backup

- `dumpsys package`: the flags are `DEBUGGABLE HAS_CODE ALLOW_CLEAR_USER_DATA`, so no
  `ALLOW_BACKUP`.
- `bmgr backupnow`: "Package tech.loable.coinbree with result: Backup is not allowed".

## iOS backup tile

The iPhone's Settings tile read "CoinBree's data is left out of iCloud and computer backups.",
which is the answer the system gave for the data folder.

## iOS leftover key

The app was uninstalled from the iPhone (iOS keeps keychain items) and installed again. It opened
at first run with no error, and the whole test passed again.
