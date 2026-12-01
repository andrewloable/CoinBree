# CoinBree architecture

Status: **locked for MVP 1 on 2026-11-28.** The MVP runs on Android, iOS and macOS; Windows and
Linux follow in version 1, and what is written about them here is the design they will be built
to. This is the intended design, checked against flutter_pear 0.4.14 as published
on pub.dev and against what earlier real-device tests of flutter_pear (versions 0.4.11 to
0.4.14) found. Statements that start "Measured" come from those tests and from Phase 0, which
checked every open assumption on real devices; its results are in
[phase0-results.md](phase0-results.md).

## Stack

| Concern | Choice | Notes |
|---|---|---|
| Framework | Flutter 3.50 stable, Dart 3.14 | One codebase for iOS, Android, Windows, macOS, Linux. No web target. |
| UI | Material 3 from the `material_ui` package | In this Flutter version the Material widgets are a package, imported as `package:material_ui/material_ui.dart`. |
| Local database | SQLite through `drift`, encrypted | Typed queries, migrations, and streams that rebuild the UI when data changes. The `sqlite3` package is built with SQLite3MultipleCiphers (see "Encryption on the device"). |
| P2P | `flutter_pear`, pinned to an exact version | Pre-1.0: minor versions may break the API. 0.4.14 or later, which fixes connections that carried no data. `flutter_pear_test` is pinned to the same version. |
| State | drift streams with `StreamBuilder` and `ValueNotifier` | No state management package until this stops being enough. |
| Crypto | `crypto` (HMAC-SHA256) and `sodium` (libsodium) | `crypto` is already a dependency of flutter_pear and derives keys. libsodium encrypts log entries (XChaCha20-Poly1305) and hashes the local password (Argon2id). |
| Key storage | `flutter_secure_storage` | Keychain, Keystore, DPAPI, libsecret. Holds the sync key and the database key, marked "this device only" so they are never part of a device backup or a keychain sync. |
| QR | `qr_flutter` to show; `camera` with `zxing2` to scan | The main way to link devices. Phones and tablets scan; every device can show a code. Not `mobile_scanner`: on Android it bundles Google ML Kit, which reports usage to Google, and CoinBree promises to send nothing anywhere. |
| App lock | `local_auth`, plus a local password | Device biometrics or screen lock on Android, iOS, macOS and Windows. A local password on Linux and on devices with neither. |
| Choosing a file | `file_selector` | Picking the PocketMoney library to import, and later a backup file. |
| Desktop window and tray | `window_manager`, `tray_manager` | Closing the window hides the app to the tray or menu bar so it keeps syncing. |
| Charts | `CustomPainter` | Two chart types (donut, bars). Adopt a chart package only if Insights grows. |
| Formatting | `intl` | Currency, number and date formats from the device locale. |

Every package is pinned to an exact version, never a range: each dependency is a supply-chain
risk in an app that holds financial records. Versions are chosen in Phase 0, not fixed here.

## Code layout

Planned, not yet created:

```
lib/
  main.dart
  data/      database tables, queries, the repository the UI talks to
  sync/      sync key, linking, peer handshake, operation log, merge
  security/  keys in secure storage, database and log encryption, app lock
  importing/ the PocketMoney importer
  ui/        screens and widgets, one folder per screen
test/        unit tests for everything outside ui/, widget tests for the entry sheet and lock
```

Rule: `ui/` reads and writes through `data/` only. `sync/` never touches the UI. The merge logic
in `sync/` is plain Dart with no Flutter or flutter_pear imports, so it can be tested without a
device.

## Data model

All tables live in one SQLite file in the app's private storage.

The shape is deliberately small: one amount and one name per transaction, an optional category,
no splits, no notes.

| Table | Columns |
|---|---|
| `account` | `id`, `name`, `type` (cash, bank, savings, card, asset, other), `currency` (ISO 4217 code), `opening_balance_minor`, `in_total`, `archived`, `note`, `sort` |
| `category` | `id`, `name`, `colour`, `archived`, `sort` |
| `txn` | `id`, `kind` (expense, income, transfer), `amount_minor`, `name`, `account_id`, `to_account_id`, `to_amount_minor`, `category_id`, `date`, `created_at` |
| `currency` | `code` (ISO 4217, the row's identity), `rate` (decimal text: main-currency units per one unit, typed in by the user, above zero, at most 10 digits after the point), `main` (0 or 1). Added in version 1, not in the MVP. The main currency is the row with `main` 1; it is synced like the rates, because a rate only means something relative to it. If two devices disagree after a sync, the row marked main with the latest change wins and the others count as not main. |
| `device` | `id` (the public key of that device's log), `name`, `platform` |

Every row in these tables also has `hlc` (when it was last changed, see "Merging"), `hlc_by`
(the ID of the device that made that change) and `deleted` (0 or 1).

`txn` is indexed on `date`, on `account_id` and on `name`. Personal use adds a few transactions
a day, so even decades of history are small for SQLite. Lists are still loaded a page at a
time.

Local-only tables, never synced: `sync_cursor` (how far each device's log has been applied),
`outbox` (changes saved locally but not yet written to the log) and `setting` (theme, last used
account, app lock).

Rules that keep the data correct on every device:

- **Money is an integer count of minor units** (centavos, cents). `250.00` is stored as `25000`.
  Never a floating point number. Amounts are always positive; `kind` gives the direction.
- **Balances are never stored.** An account balance is its opening balance plus the sum of its
  transactions, calculated by a query. Two devices with the same rows always show the same
  balance.
- **IDs are text.** New rows get a UUID v7, created on the device that creates the row, so no
  device ever needs to ask another for an ID. Imported rows keep the ID they had in PocketMoney,
  which is what makes importing the same file twice harmless.
- **`category_id` may be empty** on any transaction, and `name` may be empty too. Nothing but
  the amount, the account and the date is required.
- **Name suggestions are a query, not a table.** The entry sheet asks `txn` for the most used
  names, and for the category, account and kind of the latest transaction with a given name.
  Nothing extra is stored or synced.
- **Totals are per currency in the MVP.** Version 1 adds `currency.rate` and one combined total:
  the main currency is the `currency` row marked `main` (synced, not a setting) and has rate 1,
  rates are typed in and never fetched, and the rate is decimal text applied with integer
  arithmetic. The first main currency is the oldest account's, chosen automatically. Changing
  it clears every typed-in rate, after a warning. A currency with no rate is left out of the
  combined total and shown on its own line with "no rate".
- **Deleting marks a row `deleted = 1`.** The row stays so the deletion can reach other devices.
- **A reference may point at a deleted row**, because one device can delete a category while
  another, offline, is still using it. The app never fails on this. A transaction whose category
  is deleted shows as "No category". An account with transactions cannot be deleted in the UI,
  only archived; if a deleted account still turns out to have transactions after a sync, it is
  shown again as archived.
- **Starter categories have fixed IDs** that are the same in every install. Two devices that
  each start fresh and later sync therefore share one starter list instead of ending up with
  two copies of every category. A device that starts from a sync key or an import creates no
  starter list.
- **A transaction's `date` is a calendar date** (`2026-11-28`), not a moment in time. A purchase
  on the 28th stays on the 28th on a device in another time zone. `created_at` (UTC) orders
  transactions within a day.
- **A transfer is one row**, from `account_id` to `to_account_id`. `amount_minor` is what left
  the first account, in its currency. `to_amount_minor` is what arrived in the second, in its
  currency. When both accounts share a currency the two are equal. Transfers count as neither
  income nor spending.

## Sync design

### Overview

```
        Device A                                   Device B
 ┌────────────────────┐                     ┌────────────────────┐
 │ UI                 │                     │ UI                 │
 │  │ read / write    │                     │  ▲ rebuilds        │
 │  ▼                 │                     │  │                 │
 │ SQLite (drift)     │                     │ SQLite (drift)     │
 │  │ every change    │                     │  ▲ merge           │
 │  ▼                 │   encrypted P2P     │  │                 │
 │ A's log ───────────┼──── connection ────►│ copy of A's log    │
 │ copy of B's log ◄──┼─────────────────────┼─ B's log           │
 └────────────────────┘                     └────────────────────┘
        found each other through the sync key, no server in between
```

Each device owns **one append-only log** of the changes it made. Devices copy each other's logs
and merge them into their own SQLite database. The UI only ever reads SQLite.

### The sync key

- 16 random bytes (128 bits) from `Random.secure()`. There is no sync switch. A device has a key
  or it does not: the key is created the first time the user chooses "Add a device", or
  received when the device is linked to another. First run asks which case applies. Nothing
  touches the network before then.
- Normally passed between devices by QR code (see "Linking devices by QR code"). As text it is
  26 Crockford Base32 characters plus 2 check characters, in 7 groups of 4. Crockford Base32 has
  no I, L, O or U, so it survives being read aloud or typed.
- The 16 bytes are written as 26 characters of 5 bits each, most significant bit first, with
  two zero bits of padding at the end. The alphabet is `0123456789ABCDEFGHJKMNPQRSTVWXYZ`.
- The check characters are a weighted sum, not a hash: each of the 26 characters is multiplied
  by its position (1 to 26), the products are added, and the remainder after dividing by 1021
  is written as two characters. This rejects **every** single wrong character and every swap
  of two neighbouring characters of the key, which a hash cannot promise. A mistyped key is
  rejected on entry. Without this, a typo would silently join an empty room and look like "sync
  is not working".
- On entry the text is upper-cased, hyphens and spaces are ignored, and I and L are read as 1
  and O as 0. Any other character, a wrong length, a wrong check or non-zero padding is
  rejected.
- Stored in the platform's secure storage. Never logged, never written to SQLite, never included
  in an export.

Three values are derived from the key, so the key itself is never sent anywhere except when
linking a device:

```
topic   = HMAC-SHA256(key, "coinbree/v1/topic")   -> where devices look for each other
authKey = HMAC-SHA256(key, "coinbree/v1/auth")    -> how devices prove they hold the key
dataKey = HMAC-SHA256(key, "coinbree/v1/data")    -> encrypts every log entry
```

flutter_pear's documentation warns against `PearCrypto.unsafeTopicFromString`, because a topic
made from a string a human chose can be guessed. That warning does not apply here: the topic
comes from 128 random bits generated by the app, not from anything a person picked. It is still
only a meeting point, which is why the proof step below exists.

### Finding each other and proving it

1. Each device calls `pear.join(topic, acceptUnannounced: true)`. Hyperswarm finds other devices
   that joined the same topic and opens a connection that is encrypted end to end (Noise).
   Measured: without `acceptUnannounced` an incoming connection often never reaches the app
   (3 of 10 attempts); with it, 20 of 20. It only has this effect while the device has a single
   topic joined, which is CoinBree's normal state.
2. On every new connection, each side sends a hello message containing its device ID and a
   proof:
   `HMAC-SHA256(authKey, "hello" + ownPublicKey + remotePublicKey)`.
   `ownPublicKey` is `pear.publicKey()` and `remotePublicKey` is
   `connection.remotePublicKey`. Both are authenticated by the Noise handshake.
3. Each side recomputes the other's proof and compares it in constant time. Binding the proof to
   both public keys of this one connection means it cannot be recorded and replayed, or relayed
   by something sitting in the middle.
4. **A wrong proof**: the device closes the connection and calls `pear.refusePeer`.
5. **No hello within 5 seconds**: the device closes the connection and waits for Hyperswarm to
   make a new one, at most twice, then backs off. It does not refuse the peer, because this is
   usually one of the user's own devices on a connection that came up dead. A connection counts
   as usable only once the peer's hello has arrived, never just because it opened.

**Nothing is replicated before the proof passes.**

The topic is visible to the public DHT, so a stranger could in principle connect to it. They
would fail step 3 and receive nothing. With `acceptUnannounced` a connection can also arrive
filed under the wrong topic, so the app never trusts the topic a connection came in on. The
proof is what says which key the peer holds.

Every frame read from a peer has a size limit and is rejected above it, before it is parsed.

Messages on the connection are length-prefixed JSON sent with `connection.write`. flutter_pear
carries these on their own channel of the connection, next to log replication, so one connection
does both.

### Linking devices by QR code

Linking means getting the sync key onto a new device. A QR code does it in either direction.

**The new device scans.** A device that already has the key shows it as a QR code holding the
same 28 characters as the text form. The new device scans it, checks the check characters, and
stores the key. Nothing goes over the network.

**The new device shows, a linked device scans.** This is for a new device with no camera, such
as a desktop. It reuses the handshake above with a throwaway key:

1. The new device creates a one-time **link code** (16 random bytes) and shows a QR code holding
   the link code and its own public key (`pear.publicKey()`). It joins the topic derived from
   the link code with `acceptUnannounced: true`; this is the only topic it has.
2. A linked device scans the QR code and joins the same topic as a dialler only
   (`announce: false`), because it already has its sync topic joined. Measured: one announcing
   and one dial-only side connect; with a Mac and a phone on one Wi-Fi every link connection
   arrived on the link swarm, 0.8 to 3.1 s from scan to key and 1.9 to 3.8 s from key to the
   first successful handshake (iPhone and Android phone).
3. The two run the proof handshake, using the link code in place of the sync key. A connection
   from the public key in the QR code is handled by the link flow whichever topic it arrives
   under, and is never given to the sync handshake, which would refuse it.
4. The linked device sends the sync key over that connection, **only if the connection's
   `remotePublicKey` equals the public key in the QR code**. Someone who photographed the screen
   knows the link code but cannot be that public key, so the sync key never reaches them.
5. The new device stores the key, leaves the link topic and joins the real one.

A link code works once and expires after two minutes. Measured: two devices on different
networks take 5 to 10 seconds to find each other, 30 at worst. The new device shows the name of
the device that linked it, so the user can see it was their own.

Both QR payloads are short (under 120 characters), which keeps the code coarse and quick to
scan. Each starts with a marker that says what it is and which format version, `coinbree:k1:`
for a key and `coinbree:l1:` for a link code, so the scanner knows what it is looking at and an
unknown version is refused with "Update CoinBree on both devices". Desktops never scan; they
show a code or take the key as text.

A new desktop has to start the P2P runtime before it can show a link code, and on its first
launch that includes a one-time download. The screen says "Getting ready" until the code is
shown.

If a new device scans the link code of another new device, neither has a key to give. The app
says "That device is new too. Set up one of them first, then link the other."

**No camera on either side** (desktop to desktop): the key is shown as text on one and typed or
pasted on the other.

**A device that is already linked elsewhere.** A device belongs to one set of devices at a
time. Linking it to another set replaces its sync key. Its own entries are kept and merged into
the new set, and it stops syncing with the old one. The app says so before doing it.

### Logs and replication

- Each device opens its own log with `pear.store.get(name: ...)`. This is a Hypercore:
  append-only, signed by that device, and verifiable by everyone else. The name includes a short
  tag derived from the sync key, so **a log belongs to one sync key**. A device that gets a new
  key, by rotation or by being linked to another set, starts a new log and writes a snapshot
  into it.
- After the proof passes, the two devices exchange the list of every device they know. A
  device's ID is the public key of its log, so this list, the `device` table, is also the list
  of logs to copy.
- For each log, both sides open it (`pear.store.get(key: ...)`) and call
  `log.replicate(connection)`.
- **Replicating a log only tells a device how long it is.** Each entry is fetched from the peer
  when it is read. So a device reads every entry of every log it knows, which is also what
  lets it pass them on: if the phone synced with the laptop yesterday, the laptop can hand the
  phone's changes to the tablet today while the phone is switched off. Measured: a device that
  knew a log's length but had not read its entries could not serve them.
- **Entries are fetched many at a time, not one by one.** Measured: 1,000 entries read one after
  another took under a second on one Wi-Fi but about four minutes across the internet, because
  each read is a round trip. CoinBree reads in parallel windows of 64. Measured on a first
  sync of 5,040 entries (8.5 MB) from a Mac: 4.9 s to an iPhone and 20.7 s to an Android phone
  on one Wi-Fi, 21.5 s to an iPhone on mobile data, against 65 s and 113 s with one read at a
  time. That is fast enough that v1 needs no ranged read (see "Known limits").
- **A read can find nothing.** If no connected peer holds an entry, the read waits out its
  timeout. CoinBree treats that as "not available yet", moves on to the other logs, and tries
  again later.
- **A device's log stays in use until the sync key changes.** There is no "remove this device"
  action: dropping a log would also drop the only copy of whatever that device wrote that
  nobody has republished. The device list shows each device with the time it was last seen. A
  lost device is dealt with by changing the key, after which every remaining device starts a new
  log holding a snapshot of everything, and the old logs and their `device` rows are retired.
- **The sync topic is joined once and kept.** Measured: a device that left a topic and joined it
  again sometimes saw no connections afterwards, so the app does not leave and rejoin to
  "refresh".

### Operations

One log entry is one user action: a JSON object holding one or more operations, encrypted with
`dataKey` (XChaCha20-Poly1305, a fresh random nonce stored in front of each entry). The logs sit
on disk in flutter_pear's storage, so without this the encrypted database would have a plain
copy beside it. An entry that does not decrypt is skipped and counted, never applied.

The JSON inside:

```json
{ "v": 1, "ops": [
  { "table": "txn", "id": "0193...", "hlc": 1795852800000123, "by": "<device id>",
    "row": { "kind": "expense", "amount_minor": 25000, "name": "Groceries",
             "account_id": "...", "category_id": null, "date": "2026-11-28" } }
] }
```

An operation always carries the **whole row** as it is after the change, with the `hlc` of that
change and `by`, the device that made it. A deletion carries `"deleted": 1`. `by` is the author
of the change, not the owner of the log the operation sits in: a snapshot republishes other
devices' changes unaltered, so reading one is a true no-op for anyone who already has them.

A bulk action writes many operations into one entry, up to 500. Importing a large PocketMoney
library therefore adds a few dozen log entries, not thousands.

### Merging

`hlc` is a hybrid logical clock: the device's wall clock in milliseconds times 1,000, plus a
counter, raised above any `hlc` the device has ever seen. It behaves like a timestamp that never
goes backwards and never repeats on one device.

The merge rule is one comparison:

> Apply an incoming operation only if its (`hlc`, `by`, content) is greater than the (`hlc`,
> `hlc_by`, content) of the row already stored. Otherwise ignore it.

The three parts are compared in that order. Content is the row written as JSON with its keys
in alphabetical order, compared as text. It only matters when `hlc` and `by` are both equal,
which happens when two devices build the same row independently, for example by importing the
same PocketMoney file while holding different categories. Without it neither version would
win and the two devices would never agree.

`by` is empty for a change made on a device that is not linked yet, and for the starter
categories, which also carry `hlc` 0 so that any real edit replaces them.

Because this rule gives the same result in any order and applying an operation twice changes
nothing, every device ends up with the same rows no matter which logs arrive first. There is
nothing to "resolve" by hand.

What this means for the user: if the same transaction is edited on two devices before they sync,
the later edit wins as a whole. For one person's own devices this is rare and the outcome is
predictable.

### Never losing a local change

A save is one SQLite transaction that writes the row and adds the operation to `outbox`. A
background step then appends outbox entries to the device's log and removes them. If the app is
killed in between, the outbox entry is still there on the next start and is appended then.
Appending the same operation twice is harmless, by the merge rule.

Applying a remote log is also one SQLite transaction per batch: merge the operations and advance
`sync_cursor` together, so a crash can never skip or half-apply an entry.

### Starting to sync

Until a device is linked, nothing peer to peer runs: no log, no outbox, no network. The P2P
runtime is not even started.

When a device is first linked it writes a **snapshot** of every row it holds into its new log,
500 rows per entry, and from then on every save goes through the outbox. Snapshot rows carry
the `hlc` they already had, so they change nothing on a device that already has them.

The same snapshot is written whenever a device finds its own log empty while its database has
rows, for example after its P2P storage was lost or its sync key changed. Its device ID changes
with the new log, which is harmless.

### One running copy per desktop

Two copies of the app cannot open the same P2P storage: measured, the second fails. On desktops
the app takes an exclusive lock on a file in its data folder before opening anything. A second
launch brings the first window forward and exits.

### The desktop as home base

Phones only sync while the app is open, so a desktop that stays running is what keeps a set of
devices in step. Closing the window hides CoinBree to the tray or menu bar and it keeps
syncing. This is part of the MVP on macOS, and comes to Windows and Linux with them in
version 1.

- The first close says so in a plain note. Quit is in the tray menu and on the usual shortcut. A
  setting turns the behaviour off, so that closing quits.
- Getting the window back: the tray icon, the Dock icon on macOS, or simply launching CoinBree
  again (the single-copy rule above shows the running window).
- Some Linux desktops, stock GNOME among them, draw no tray icon. There the app says "CoinBree
  is still running. Open it again to see it."
- A hidden app is locked like any other time. Sync continues behind the lock; nothing is shown.
- Starting CoinBree automatically at sign-in is not in version 1.

### Why not Autobase

flutter_pear also offers `PearBase` (Autobase), a ready-made multi-writer structure. It was
considered and set aside for v1:

- Its map recipes can read one key at a time and report "something changed" with no detail.
  There is no way to list or scan from Dart, which a transaction list needs.
- Every new device must be admitted as a writer by an existing one, and a reinstalled app counts
  as a brand new writer.
- Autobase can reorder entries that have not been confirmed by a majority of its indexers.
  Personal devices are rarely online together, so much of the data would stay unconfirmed.

One log per device avoids all three, and the merge rule above is small enough to test
exhaustively.

## Reaching each other

- **Discovery uses the public Hyperswarm DHT.** There is no CoinBree server, but devices do need
  internet access to find each other, and they depend on the DHT's public bootstrap nodes run by
  the Pear project. Not measured: whether two devices on the same Wi-Fi sync with no internet
  at all (no network without internet could be arranged in Phase 0; the Phase 3 device check
  covers it). Until then, assume internet is needed to find each other.
- **Most home and mobile networks allow a direct connection** (hole punching). Measured on one
  home Wi-Fi and one mobile carrier: 60 of 60 attempts connected directly, in well under a
  second on the same Wi-Fi and in about 7 seconds across networks, including phone to phone on
  mobile data. Networks that randomise ports were not tested. Two devices that are both behind
  such strict NATs may fail to connect.
- **Two phones away from home may not reach each other directly.** Measured across networks:
  a Mac at home and a phone on mobile data connected in 4 and 5 of 5 joins (9 to 29 s); an
  iPhone at home and an Android phone on mobile data in 3 of 5, the reverse in 2 of 5 (up to
  54 s); two phones on mobile data with the same carrier in 0 of 5. The joining order matters: a
  phone on mobile data that joined first was not reached by a Mac joining about 30 s later (no
  connection in two minutes), while the Mac joining first connected 5 of 5, so the device on
  mobile data is reached when it is the one that dials. Such phones sync through a
  device both can reach, such as the Mac at home, which is why a desktop home base is part of
  the MVP.
  flutter_pear supports a relay the user runs themselves (`Pear.setRelayKey`). CoinBree v1 ships
  with no relay. An advanced setting for a self-hosted relay is a later option.
- **Both apps must be running.** On phones, flutter_pear suspends the P2P worklet about 20
  seconds after the app goes to the background, and the OS may stop it sooner. Measured with
  flutter_pear 0.4.15: sync stopped 20 s (Android) and 22 s (iPhone) after the app left the
  screen; on return the phones reconnected 1 to 3 s later and every entry written meanwhile
  arrived at once. Desktops have no such limit.

## Security

| Threat | Defence |
|---|---|
| Someone watches the network | Connections are encrypted end to end by Hyperswarm (Noise). |
| A stranger joins the topic | They cannot produce the proof, so the connection is closed before any data moves. |
| Someone guesses the sync key | 128 random bits. Guessing is not practical. |
| Someone photographs a QR code on a screen | A sync key QR is the key itself, so it is shown only on request and the screen says to keep it private. A link code QR is useless to them: the key is sent only to the public key inside the code, once, within two minutes. |
| The sync key leaks | The holder can read and write everything. The user creates a new key on a trusted device and links the others to it again. Old data already copied cannot be recalled. |
| A device is lost or stolen | App lock guards the screens, and the database and logs are encrypted with keys in the device's secure storage. Rotate the sync key from another device. |
| Another program reads the app's files | The database and the log entries are encrypted. |
| Records end up in a cloud backup | The app's data and keys are excluded from device backups. |
| A device has a wrong clock | A clock far in the future would make that device's edits win. v1 accepts this and shows a warning when an incoming `hlc` is more than a day ahead. |
| All devices are lost | Every linked device is a full copy, so this means losing all of them at once. Nothing then recovers the data except an exported backup file (from version 1). |
| A mistake is synced | A wrong edit or deletion reaches every device. Undo covers the moment after; the version 1 backup file covers the rest. |
| Something in the app phones home | Nothing does: no analytics, crash reporting, update check or remote configuration. A release check captures the app's traffic and fails on any destination that is not the DHT, a peer, or the one-time runtime download on a desktop. |

Not in v1: removing one device without changing the key, per-device permissions.

## App lock

The lock is a gate on the app's screens. It is part of the MVP.

| Platform | Mechanism | Fallback inside the OS |
|---|---|---|
| iOS, iPadOS | `local_auth`: Face ID, Touch ID | Device passcode |
| Android | `local_auth`: fingerprint, face | Device PIN, pattern or password |
| macOS | `local_auth`: Touch ID | Mac login password |
| Windows | `local_auth`: Windows Hello | Windows Hello PIN |
| Linux | Local password | None: `local_auth` has no Linux support |

`local_auth` is called with device credentials allowed, so a failed fingerprint falls back to the
device's own PIN or password and CoinBree never sees or stores it. `local_auth` has no Linux
implementation. Any error from it, including "not implemented", counts as "this device cannot
authenticate" and never as a crash. Measured: on a Mac, Touch ID unlocks and a refused finger
falls back to the login password; on an iPhone, Face ID unlocks and the passcode works instead;
on an Android phone, a fingerprint or the PIN unlocks, and a phone with no screen lock reports no
device unlock (`isDeviceSupported` false), so CoinBree uses its local password there. Windows
is measured with Phase 7.

**Choosing the mechanism.** At launch the app asks `local_auth` whether the device can
authenticate. If yes, that is the lock, on by default. If no (Linux, or a device with no
biometrics and no screen lock), the app asks for a local password.

**The local password.**

- Stored as an Argon2id hash (libsodium's password hash, with its own random salt) in the
  platform's secure storage. The password itself is never stored.
- On Linux, secure storage is the desktop's secret service (GNOME Keyring, KWallet). Where none
  is running, the app falls back to a file in its own data folder readable only by the user
  (mode 0600), and says so in Settings. The same fallback holds the sync key.
- **Never synced.** It is not in SQLite, not in any operation, not in the log, not in a backup
  file, and never written to log output. The same goes for the lock setting and timeout, which
  live in the local-only `setting` table. Every device has its own.
- Wrong attempts are slowed with a growing delay, kept across restarts.
- It cannot be recovered. Clearing it means erasing the app's data on that device and linking
  again; the data returns from the other devices.

**When it locks.** On launch and after a chosen time in the background. While locked the app
draws only the lock screen: on Android the window is marked secure so the app switcher and
screenshots show nothing, and on the other platforms the content is covered as soon as the app
loses focus. Screenshots of an unlocked app are not blocked. Sync may keep running behind the
lock screen; nothing is displayed. The lock timeout defaults to one minute in the background.

**Re-asking.** Showing the sync key or a link QR code requires an unlock immediately before,
even in an unlocked app.

**What it does not do.** The lock is a gate on the screens. What protects the files is
"Encryption on the device" below; the two are separate, and the database key is not derived
from the local password.

**Why not passkeys.** A passkey authenticates to a relying party: a website or server with its
own domain. CoinBree has none, by design. The device's biometric or screen lock, which is what
guards a passkey locally, is used directly instead.

## Encryption on the device

Part of the MVP, from the first build, so no unencrypted file ever has to be converted.

**The database.** The whole SQLite file is encrypted with SQLite3MultipleCiphers, which the
`sqlite3` package builds in when `pubspec.yaml` asks for it:

```yaml
hooks:
  user_defines:
    sqlite3:
      source: sqlite3mc
```

- The key is 32 random bytes, created on first run and kept in secure storage, "this device
  only". It is given to SQLite as a raw key before anything else touches the file.
- On opening, the app asks SQLite which cipher is active. No answer means the build is not the
  encrypted one, and the app refuses to open or create the database. An unencrypted build can
  therefore never write data by mistake.
- The encrypted library is downloaded at build time and checked against a pinned hash. Nothing
  is fetched while the app runs.

**The sync logs.** Encrypted entry by entry with `dataKey`, as described under "Operations".

**What this protects against.** Another program or another user reading the files, a copy of
the app's folder, a disk taken out of the machine. **What it does not:** someone who can unlock
the device's own secure storage as the user. On Linux with no secret service, the keys sit in a
file next to the data and the encryption protects only against a copy of the database alone;
Settings says so.

**Device backups.** CoinBree's data is kept out of cloud and device-to-device backups, so
records never reach Apple's or Google's servers:

| Platform | How |
|---|---|
| Android | Backup and device transfer are turned off for the whole app in the manifest (`allowBackup` off, and extraction rules that exclude everything, combined with the rules flutter_pear already ships). |
| iOS | The app's data folder is flagged as excluded from backup. |
| All | Keys in secure storage are "this device only", so they are not carried by a backup or by keychain syncing. |

flutter_pear's own storage folder on iOS. Measured: it is not left out of a backup by default
(both it and the application support folder reported "excluded from backup: false"), so CoinBree
sets the flag on it itself at every start. Either way its contents are encrypted log entries
whose key never leaves the device.

A restored or replaced phone therefore starts empty and is linked again by QR code. On iOS,
keychain entries can outlive an uninstalled app; on first run the app discards any key it finds
without a database to go with it.

## Platform requirements

These come from flutter_pear and must be applied in Phase 0.

| Platform | Requirement |
|---|---|
| Android | `minSdk = 29` (Android 10) in `android/app/build.gradle.kts`. |
| iOS | `NSLocalNetworkUsageDescription` in `ios/Runner/Info.plist`. flutter_pear's README lists iOS as validated on the simulator; it has since been measured starting, connecting and replicating on real iPhones. Phase 0 repeats that with CoinBree's own flows. |
| macOS | App Sandbox disabled in both entitlements files, `NSLocalNetworkUsageDescription` added, deployment target 10.15.4 or later. `dart run flutter_pear:doctor --fix` applies all three. **With the sandbox off the app cannot go on the Mac App Store.** It ships as a notarised download. |
| Windows, Linux | No extra build setup. |
| All desktops | flutter_pear downloads the `bare` runtime on first launch, so the first launch needs internet. |

Also needed: `NSFaceIDUsageDescription` on iOS, the biometric permission and a
`FlutterFragmentActivity` main activity on Android (both required by `local_auth`), camera
permission text for QR scanning on iOS and Android (the scan screen handles a refused permission
itself, with a way to enter the key as text), and `libsecret` on Linux for secure storage.

## Backup and export

Part of version 1, not the MVP. In the MVP, sync is the backup: every linked device holds a full
copy.

- **CSV export** of transactions, for spreadsheets: one row per transaction, newest first, with
  the columns date, kind, name, amount, currency, account, to_account, to_amount, to_currency
  and category. Amounts are positive decimals; the kind gives the direction. Deleted
  transactions are left out, and a name that starts with `=`, `+`, `-` or `@` gets a leading `'`
  so a spreadsheet does not run it as a formula. The file is
  `coinbree-transactions-YYYY-MM-DD.csv`.
- **Backup file**: one plain JSON file, `coinbree-backup-YYYY-MM-DD.json`, with every row of the
  synced data tables (accounts, categories, transactions, and currencies from Phase 6).
  Linked-device rows are left out: they belong to a sync key, not to the data. The file is not
  encrypted, and the app says so before exporting. Import merges it using the same merge rule
  as sync, so importing twice or importing an old backup is safe. A new install can start
  from a backup file: the fourth choice of the first-run question, which adds no starter list.
- **Saving**: a desktop shows the system save dialog; a phone hands the file to the system
  share sheet (`share_plus`) and deletes its temporary copy right after.
- **Reminder**: Home shows "Back up your data" when there is at least one transaction and
  either no backup was ever made and the first transaction is more than 14 days old, or the
  last backup is more than 30 days old and something changed since. Later hides it for 7 days.
- The sync key is never part of either file.

## Importing from PocketMoney

A PocketMoney library (`.pmdb`) is a plain SQLite database. The importer opens it read-only with
the same SQLite library the app already uses, maps five of its tables to CoinBree rows, and
writes them in one database transaction. Its two linked rows per transfer become one transfer
row. The structure, the full field mapping and the rules are in
[04-pocketmoney-import.md](04-pocketmoney-import.md).

Real libraries are personal data. The repository ignores `data/`, and no test depends on a real
file: the optional real-library test takes its path from the `COINBREE_PMDB` environment
variable and is skipped when that is not set.

## Testing

| Layer | How |
|---|---|
| Merge rule | Unit tests in plain Dart. The key test generates random operations, including ones that share an `hlc` and `by` but differ in content, applies them to several replicas in different orders with duplicates, and asserts every replica ends with identical rows. |
| Money | Unit tests for parsing and formatting amounts in minor units, including currencies with 0 and 3 decimal places. |
| Sync key | Unit tests for encode, decode and check characters, including every single-character typo and every swap of two neighbouring characters, for several keys. |
| Peer handshake and replication | Tests against `flutter_pear_test`, flutter_pear's in-memory fake swarm. Every test uses its own log name and its own storage folder: logs persist between runs, and two nodes cannot share one storage. |
| Entry sheet | Widget tests: tapping a known name fills its last category, account and direction and saves nothing; Save records it; a new name saves with no category; undo removes it. |
| Name suggestions | Unit tests for ordering by use and recency, and for what a name remembers. |
| Encryption | A database opened with a raw key has no SQLite header and no readable text in the file; the wrong key fails; the right key reads it back; a build without the cipher refuses to open. A log entry round-trips, and a changed byte makes it fail to decrypt. |
| App lock | Unit tests that the right password verifies and a wrong one does not, for the growing delay, and that no operation or synced table ever contains the lock setting or password. Widget tests for the lock screen with `local_auth` faked as available and as unavailable. |
| PocketMoney import | A tiny `.pmdb` built by the test with invented data, plus the optional real-library test. Cases are listed in 04-pocketmoney-import.md. |
| Real devices | A manual matrix in each phase: phone to Mac, phone to phone, across two networks, with one side offline while editing. |

How strictly: tests are written first, and every line outside `lib/ui/` and generated code is
covered (`flutter test --coverage`). The full rule is in 03-roadmap.md, "How the work is done".

## Known limits

- The logs only grow. A few years of personal use is small (tens of thousands of entries), so v1
  does not compact them. The planned fix when needed is a snapshot entry that replaces a
  device's earlier history.
- flutter_pear reads a log one entry at a time, and each read is a network round trip. Imports
  and snapshots are batched, so the expensive case is years of daily use, a few entries a day.
  Reading in parallel windows of 64 makes a first sync of 5,000 entries take 5 to 21 s on one
  Wi-Fi and about 21 s across the internet (measured in Phase 0), so v1 needs no ranged read.
  One would help a library many times larger.
- Two flutter_pear apps on one Mac shared one store up to flutter_pear 0.4.14, and the second
  could not sync. Since 0.4.15, which CoinBree uses, each app has its own store.
- A desktop app that is killed (not quit) can leave flutter_pear's runtime running, holding the
  store, so the next start fails until that process ends. Reported to flutter_pear.
- After a sync key change the old logs stay on disk, unreadable and unused, because flutter_pear
  has no call to delete a log. They are small. Removing them waits for that call.
- A first sync shows progress ("Receiving 1,240 of 5,000") instead of an idle spinner, because
  across the internet it can take minutes.
