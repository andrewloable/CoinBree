# CoinBree privacy policy

Last updated 1 December 2026.

CoinBree is a money tracker that keeps your records on your own devices. There is no CoinBree
account and no CoinBree server.

## What CoinBree stores, and where

Your accounts, categories and transactions are stored on each of your devices, in a database
encrypted with a key kept in that device's secure storage. On a Linux desktop with no keyring
service the key is kept in a file next to the data, readable only by you, and the app says so in
Settings.

CoinBree's data is left out of iCloud and Google device backups.

## What CoinBree sends, and to whom

When you link your devices, your records travel between them, and only between them, over an
encrypted connection. Each change is also encrypted with your sync key before it leaves the
device. Nobody else, the CoinBree project included, can read it.

To find each other, your devices use the public Hyperswarm network. That network can see that
some device is looking for a meeting point (a random-looking value made from your sync key) and
the device's network address. It never sees your records, your sync key or your name.

On its first launch, CoinBree on a Mac, Windows or Linux computer downloads the open-source
runtime it needs to connect, checks it against a fixed checksum and keeps it. This happens once.

## What CoinBree never does

There is no account, no analytics, no telemetry, no ads, no crash reports, no update check and no
remote configuration. CoinBree sends nothing to the project or to anyone else.

## Files you make

A backup file or a CSV export goes only where you choose to save or share it. These files are
not encrypted; the app says so before making one.

## Permissions

- **Camera:** to scan the QR code that links your devices. Nothing is recorded or kept.
- **Local network and internet:** to find your other devices and sync with them.
- **Face ID, Touch ID, fingerprint or your device's screen lock:** to unlock CoinBree. The app
  only learns whether the unlock succeeded.
- **Files you pick:** to import a PocketMoney library, restore a backup, or save an export.

## When you delete CoinBree

Your records exist only on your devices. On a phone, removing the app removes its data; its keys
may stay in the phone's secure storage, where they open nothing once the data is gone. On a
computer, removing the app leaves its data folder; delete the CoinBree folder in the app's data
location to remove it. Your other linked devices keep their copies.

## Contact

Questions about this policy: CONTACT_EMAIL_TBD
