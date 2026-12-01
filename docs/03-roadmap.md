# CoinBree roadmap

Status: **locked for MVP 1 on 2026-11-28.** Nothing below is built yet. Phases run in order. A
phase is finished only when every exit check passes.

The MVP scope, the decisions table and the MVP phases are agreed. A change to any of them needs
the owner's decision and is recorded in the Decisions table in the same change as the documents
it touches.

Background: [01-product-plan.md](01-product-plan.md) says what the app does,
[02-architecture.md](02-architecture.md) says how, and
[04-pocketmoney-import.md](04-pocketmoney-import.md) covers the PocketMoney import.

## Two milestones

| Milestone | Phases | What it is |
|---|---|---|
| **MVP 1** | 0 to 4, then a two-week trial | Record income and expenses and keep track of them, on every device. Entry, accounts and transfers, optional categories, PocketMoney import, peer to peer sync with a desktop home base, app lock, encryption on the device. Runs on **Android, iPhone and iPad, and Mac**. Installed directly on the owner's devices. |
| **Version 1** | 5 to 8 | The public release. Adds backup and export, insights, a combined total across currencies, Windows and Linux, and store packaging. |

## Where things stand

Done:

- Flutter project for iOS, Android, Windows, macOS and Linux (`tech.loable.coinbree`)
- App name and launcher icons on Android, iOS, macOS and Windows
- Brand assets in [branding/](../branding/README.md)
- These plan documents

Not started: everything below. The app currently shows a placeholder screen.

## How the work is done

- **Test first.** For everything outside `lib/ui/`, the test is written before the code and is
  seen to fail.
- **100% line coverage of non-UI code**, measured with `flutter test --coverage`. Generated
  files (drift's `.g.dart`) and `lib/ui/` are excluded. Screens get widget tests where a phase's
  exit checks name them.
- **A review behind every task.** Each task has its own review task. Work that builds on a task
  stays blocked until that task's review is closed, and a review cannot close while a fix it
  asked for is still open.
- **Every phase ends with** `flutter analyze` clean, `flutter test` passing, coverage at 100%
  for non-UI code, and the app built and run on Android, an iPhone or iPad, and a Mac.
- **Windows and Linux are not built or checked during the MVP.** Their folders stay in the
  project and nothing is written that only works on the MVP platforms without saying so, but
  they are first built in Phase 7.

A note on real data: checks below that say "a real library" are optional and run locally, with
the `COINBREE_PMDB` environment variable pointing at a PocketMoney file kept in the git-ignored
`data/` folder. They are skipped everywhere else.

---

# MVP

## Phase 0: prove the sync foundation

The whole product depends on flutter_pear behaving as the architecture assumes on real devices.
This phase is a throwaway spike that answers that before any feature is built.

Much of this ground is already covered: flutter_pear has been measured on real phones and
desktops in earlier work (connecting, replicating, a real iPhone, behaviour in the background),
and those results are written into 02-architecture.md as "Measured". Phase 0 repeats them for
CoinBree's own flows and answers what is still marked "Verify in Phase 0".

Work:

1. Add `flutter_pear` at an exact version. Apply the platform requirements from
   02-architecture.md (Android `minSdk 29`, the iOS and macOS `Info.plist` entries,
   `dart run flutter_pear:doctor --fix` on macOS).
2. Build a one-screen test app: generate a sync key, link a second device by QR code in both
   directions, join the derived topic with `acceptUnannounced`, run the proof handshake,
   replicate one log each way, and show received entries.
3. Run it on the device pairs below, in this order. The Mac is the always-on home base.
   1. Android phone and Mac
   2. iPhone or iPad (a real device) and Mac
   3. Android phone and iPhone

Exit checks:

- [x] The test app builds and starts on Android, iOS and macOS.
- [x] Each pair above exchanges entries on the same Wi-Fi.
- [x] Each pair above is tried across two different networks (home Wi-Fi and mobile data), and
      the pairs that cannot connect are written down. There is no relay in version 1, so this
      list is what users will be told.
- [x] A real iPhone or iPad, not only the simulator, connects and replicates.
- [x] A device holding the wrong key is refused and receives nothing.
- [x] A phone links by scanning a QR code shown on a desktop.
- [x] A desktop with no camera links by showing a QR code that a linked phone scans, and
      receives the sync key over the connection.
- [x] The link flow works with the new device announcing and the linked device dial-only, on
      the same Wi-Fi and across two networks, within the two-minute limit.
- [x] A connection whose hello does not arrive in 5 seconds is closed and replaced, and the pair
      still syncs.
- [x] A second copy of the app started on the same Mac does not open the storage; it brings
      the first window forward and exits.
- [x] An encrypted database (SQLite3MultipleCiphers) opens and reads back on Android, iOS and
      macOS in the same build as flutter_pear, and `sodium` builds beside both.
- [x] Answered: on Android, iOS and macOS, does `local_auth` unlock with biometrics and with
      the device's own PIN or password? The table in 02-architecture.md is corrected to match.
- [x] A device that was offline receives entries written while it was away, including entries
      from a third device that is now switched off.
- [ ] A phone that was closed all day catches up from a desktop that stayed running. Not run:
      the owner dropped long tests (Decisions, Long tests).
- [x] Measured, on one Wi-Fi and again with one side on mobile data: time for a new device to
      receive 20,000 transactions written as 40 batched entries of 500, plus 5,000 single
      entries, reading in parallel windows. Earlier tests read 1,000 single entries in under a
      second on one Wi-Fi and in about four minutes across the internet when read one by one.
      If the mobile-data time is over two minutes, add a ranged read to flutter_pear before
      Phase 3.
- [x] A read of an entry that no connected peer holds is reported as "not available yet" and
      does not stall the other logs.
- [x] Answered: is flutter_pear's storage folder left out of an iOS device backup?
- [ ] Answered: do two devices on one Wi-Fi sync with no internet at all? Not answered: the owner
      left it to the Phase 3 device check (Decisions, Sync with no internet).
- [x] Answered: on a Mac, where the sandbox is off and flutter_pear keeps its storage in a
      folder shared by every app that uses it, can CoinBree run while another flutter_pear app
      is running, and do the two leave each other's logs alone?
- [x] Answered: how long after backgrounding does sync stop on Android and on iOS?

If a check fails, the architecture document is corrected before moving on.

## Phase 1: record and keep track

A complete single-device tracker. This phase alone is already usable.

Work: the encrypted database, backup exclusion on phones, database tables and repository,
first-run flow with the starter categories, accounts (each with a currency, "include in total"
and archive), transfers, optional categories, the entry
sheet with name suggestions, Home, Transactions with search and filters, Settings, light and
dark themes, adaptive layout (bottom bar on phones, side rail on wider screens).

Exit checks:

- [x] An income or an expense can be recorded in four actions: +, amount, name, Save.
- [x] Tapping a name that was used before fills in that name's last category, account and
      direction, and records nothing until Save is tapped.
- [x] A new name saves with no category, and appears among the suggestions next time.
- [x] Undo removes a transaction that was just saved.
- [x] Balances are correct after expenses, incomes, transfers, edits and deletions (unit
      tested).
- [x] A transfer between two currencies asks for both amounts, and each account's balance moves
      by its own amount (unit tested).
- [x] Amounts are stored as integer minor units and never as floating point (unit tested with
      0, 2 and 3 decimal currencies).
- [x] Home shows one total per currency and leaves out accounts with "include in total" off
      (unit tested).
- [x] Transfers count as neither income nor spending in the month summary (unit tested).
- [x] An account that has transactions can be archived but not deleted. A transaction whose
      category was deleted shows as "No category".
- [x] Keyboard entry works on desktop: Ctrl+N or Cmd+N, amount, Tab, name, Enter, Enter.
- [x] The database file has no SQLite header and no readable text, the wrong key fails to open
      it, and a build without the cipher refuses to create it (tested).
- [x] On Android the app's data is in no device backup or device transfer; on iOS the data
      folder is flagged as excluded from backup. Keys in secure storage are "this device only".
- [x] After uninstalling and reinstalling on iOS, a leftover key with no database is discarded
      and the app starts fresh.
- [x] `flutter analyze` and `flutter test` pass.

## Phase 2: bring the history in

Import of a PocketMoney library, as specified in 04-pocketmoney-import.md. It comes before sync
for two reasons: a long real history is the best test of sync, and the entry suggestions only
become useful once there are names to suggest.

Work: the importer, the import screen with a summary before confirming, the built-in test file.

Exit checks:

- [x] Every test in the "Tests" table of 04-pocketmoney-import.md passes
      (`test/importing/importer_test.dart`, `test/importing/real_library_test.dart`).
- [x] Importing the same file twice changes nothing (`import twice`; phase2-results.md, Import
      twice).
- [x] A transaction edited after import keeps its edit when the file is imported again
      (`import after an edit`).
- [x] A real library: transaction count equals the PocketMoney count minus one per transfer
      pair, and every account balance equals PocketMoney's (phase2-results.md, Real library
      test and Balances).
- [x] A real library: scrolling Transactions and searching by name stay smooth on a mid-range
      phone (phase2-results.md, Scrolling and search; measured on a recent iPhone, accepted by
      the owner on 2026-11-29 in place of a mid-range phone).
- [x] No file from `data/` is tracked by git (`git ls-files data` prints nothing).

## Phase 3: sync

Work: the first-run question ("Do you already use CoinBree on another device?"), sync key
creation on the first "Add a device", secure storage, linking by QR code in both directions
with `camera` and `zxing2`, the text key as a fallback (type or paste), the encrypted operation
log and outbox, the snapshot, the merge rule, the peer handshake, the device list, the sync
status line and first-sync progress, the wrong-clock warning, the single-copy lock, and the
desktop home base (hide to tray or menu bar on close).

Exit checks, merging and safety:

- [x] The convergence test passes: random operations applied to several replicas in different
      orders, with duplicates, give identical rows. It includes operations that share an `hlc`
      and `by` but differ in content.
- [x] A device that answers "No, this is my first" has no key, starts no P2P runtime and makes
      no network connection until "Add a device" is chosen.
- [x] There is no way in the UI to create a second, separate key on a device that could have
      been linked: a second device only ever joins by linking.
- [ ] Log entries on disk are not readable: a search of the P2P storage folder for a known
      transaction name finds nothing.
      Not run: hands-on device checks skipped by the owner (Decisions, Hands-on device checks).
- [x] An entry that fails to decrypt is skipped and counted, and the rest of the log still
      applies.
- [x] After a sync key change, every device starts a new log with a snapshot, and a device still
      on the old key can read nothing written afterwards.

Exit checks, desktop:

- [ ] Desktop: closing the window hides the app to the tray or menu bar and a change made on a
      phone still arrives. The first close explains this. Quit ends it. The setting turns it
      off. Checked on macOS.
      Not run: hands-on device checks skipped by the owner (Decisions, Hands-on device checks).
- [ ] Desktop: launching CoinBree again while it is hidden shows the running window.
      Not run: hands-on device checks skipped by the owner (Decisions, Hands-on device checks).

Exit checks, linking:

- [ ] A new phone is linked by scanning a QR code on a linked device, with nothing typed.
      Not run: hands-on device checks skipped by the owner (Decisions, Hands-on device checks).
- [x] A QR code of an unknown format version is refused with a message, and two new devices
      scanning each other are told to set one up first.
- [x] The device list shows every device with its last-seen time and offers no way to remove
      one.
- [ ] A new desktop is linked by showing a QR code that a linked phone scans, with nothing
      typed.
      Not run: hands-on device checks skipped by the owner (Decisions, Hands-on device checks).
- [x] A link code cannot be used twice, and stops working after two minutes.
- [x] A device that knows the link code but has a different public key from the one in the QR
      code is not sent the sync key (tested against the fake swarm).
- [x] Every single-character typo of a typed sync key is rejected on entry, and so is every
      swap of two neighbouring characters of the key.

Exit checks, syncing:

- [x] A snapshot read by a device that already has those rows changes nothing: no row's `hlc`
      or `hlc_by` moves.
- [x] Killing the app immediately after a save does not lose the change, and it still reaches
      the other device.
- [x] Two devices edited offline, including the same transaction on both, show identical data
      after connecting.
- [x] A new device joining with the key receives the full history, and shows progress while it
      arrives.
- [x] A device used alone for a while and then linked delivers everything it already held to
      the new device (the snapshot).
- [x] A device whose P2P storage was erased, with its database intact, publishes a new snapshot
      and the other devices end up with no duplicates.
- [x] A device already linked to one set of devices is linked to another: it warns first, keeps
      its entries, and stops syncing with the old set.
- [x] A device that already has entries of its own keeps them when it joins a key; both sets are
      present on both devices afterwards.
- [x] Two devices that each started fresh and then sync have one starter list of categories, not
      two.
- [x] One device deletes a category while another, offline, uses it. After syncing, neither
      crashes and the transaction shows as "No category" on both.
- [ ] A real library, imported on one device, arrives complete on a second device, with equal
      account balances on both.
      Not run: hands-on device checks skipped by the owner (Decisions, Hands-on device checks).
- [x] The same PocketMoney file imported separately on two devices that then sync produces no
      duplicates.
- [x] Creating a new sync key cuts off a device that still has the old one.
- [x] The status line is correct in each state: in sync, searching, offline.
- [ ] The device pairs from Phase 0 are repeated with the real app.
      Not run: hands-on device checks skipped by the owner (Decisions, Hands-on device checks).

## Phase 4: app lock

The app holds real financial records, so it is locked before it is relied on daily. The design
is in the "App lock" section of 02-architecture.md.

Work: the lock screen, unlocking with the device's own biometrics or screen lock through
`local_auth`, the local password for devices that have neither, the lock timeout, hiding the
app's contents in the app switcher, asking again before showing the sync key or linking a
device.

Exit checks:

- [x] On Android, iOS and macOS the app unlocks with the device's biometrics, and with the
      device PIN, passcode or password when biometrics fail.
- [x] On a device with no biometrics and no screen lock, the app asks the user to set a local
      password and unlocks with it.
- [ ] While locked, the app shows no financial data, including in the app switcher and in
      desktop window previews.
      Not run: hands-on device checks skipped by the owner (Decisions, Hands-on device checks).
- [x] The app locks on launch and after the chosen time in the background.
- [x] Showing the sync key or a link QR code asks for an unlock first.
- [x] The local password is stored only as an Argon2id hash in the device's secure storage.
      It appears in no sync log entry, no database table that is synced, and no log output
      (checked by test).
- [x] Two linked devices each keep their own lock setting and password. Changing either on one
      device changes nothing on the other.
- [x] Repeated wrong passwords are slowed down with a growing delay.
- [x] A forgotten local password can only be cleared by erasing the app's data on that device.
      After linking again by QR code, the data comes back from the other devices.

## The MVP trial

Phase 4 passing makes the MVP complete. It is **done** after two weeks of real use.

For two weeks the owner records everything in both CoinBree and PocketMoney, on an Android
phone, an iPhone or iPad, and a Mac, and imports the PocketMoney library into CoinBree again at
least once a week to compare.

Exit checks:

- [ ] Every account balance in CoinBree equals PocketMoney's at the end of each week.
      Not run: the trial was dropped with the long tests (Decisions, Long tests).
- [ ] No transaction was lost and none appears twice, on any device.
      Not run: the trial was dropped with the long tests (Decisions, Long tests).
- [ ] Every device shows the same balances after syncing.
      Not run: the trial was dropped with the long tests (Decisions, Long tests).
- [ ] Re-importing the PocketMoney library produced no duplicates of entries already made in
      both apps by hand. If it did, the result is written down and the import rules are
      revisited before version 1.
      Not run: the trial was dropped with the long tests (Decisions, Long tests).
- [ ] Problems found are filed and fixed, and the two weeks start again for anything that lost
      or duplicated data.
      Not run: the trial was dropped with the long tests (Decisions, Long tests).

In the MVP, sync is the backup: every linked device holds a full copy. PocketMoney stays in use
until the trial passes.

---

# Version 1

## Phase 5: safety net

Backup comes first after the MVP. Sync protects against losing a device, but it also copies a
mistake to every device; a backup file protects against both.

Work: backup file export and import, backup reminders, CSV export.

Exit checks:

- [x] Importing a backup into an empty install restores every account, category and
      transaction.
- [x] Importing the same backup twice changes nothing.
- [x] Neither export contains the sync key, the lock setting or the local password.

## Phase 6: insights and one total

Work: spending by category with "No category" as its own slice, spending by name, income
against spending by month, a typed-in rate per currency, one combined total on Home.

Exit checks:

- [x] Report totals match the sum of the transactions they cover (unit tested).
- [x] Reports total each currency separately. Nothing in a report adds amounts of different
      currencies.
- [x] Transfers are left out of income and spending.
- [x] The Home total uses the typed-in rates, and changing a rate changes the total and no
      stored amount (unit tested).
- [x] A real library: each view opens in under a second.

## Phase 7: Windows and Linux

The MVP is checked on Android, iPhone, iPad and Mac only. This phase brings the two remaining
desktops up, on real machines, since neither can be built from a Mac.

Work: first builds on Windows and Linux, and whatever each needs: Windows Hello for the app
lock, the Linux local password, the tray on both, the single-copy rule on both, secure storage
on both, the launcher icon on Linux.

Exit checks:

- [ ] `flutter build windows` and `flutter build linux` succeed on those machines, with
      flutter_pear, the encrypted database and `sodium`.
- [ ] Every exit check of Phases 1 to 4 is repeated on Windows and on Linux.
- [ ] Windows unlocks with Windows Hello, and with a local password where Hello is not set up.
- [ ] Linux unlocks with the local password.
- [ ] On a Linux desktop with no secret service running, the keys are kept in the 0600 fallback
      file, the app still starts, and Settings says the keys are stored beside the data.
- [ ] Closing the window hides the app to the tray on Windows and on a Linux desktop that has
      one. On a Linux desktop without one, the app says it is still running, and launching it
      again shows the window.
- [ ] A Windows PC and a Linux PC each link to a phone by showing a QR code, and sync with a
      Mac, an Android phone and an iPhone.

## Phase 8: release

CoinBree is a public, open source release under the MIT licence.

Work: store listings and screenshots, privacy policy (the short version: we collect nothing),
signing and packaging per platform, a public beta.

| Platform | Package | Notes |
|---|---|---|
| Android | Play Store, plus an APK download | `minSdk 29`. |
| iOS | App Store | Local network and camera permission texts. |
| macOS | Notarised DMG, direct download | Not the Mac App Store: flutter_pear needs the sandbox off. |
| Windows | Installer or MSIX | Code signing certificate needed. |
| Linux | AppImage first | Linux has no icon slot in the Flutter template; packaging uses `branding/png/icon-rounded-512.png`. |

Exit checks:

- [ ] A fresh install on each platform completes first run and records a transaction.
- [ ] A fresh install on each platform joins an existing sync key and receives the data.
- [ ] Screenshots and store listings show invented data only.
- [ ] The repository holds no personal data: no real finance files, no local paths, no keys.
- [ ] A traffic capture of each platform's release build, taken while using and syncing the
      app, shows only the DHT and the user's own devices, plus the one-time runtime download on
      a desktop's first launch. Any other destination fails the release.
- [ ] Beta users report no lost or duplicated transactions over two weeks.

## After version 1

In rough order of value: suggested categories for past transactions that have none, recurring
transactions, budgets, an optional self-hosted relay, receipt photos, a phone home screen
widget, CSV import from other apps, more languages, log compaction.

## Decisions

Settled by the owner:

| Decision | Outcome |
|---|---|
| MVP scope | Income and expense entry, several accounts with transfers, optional categories, PocketMoney import, peer to peer sync with a desktop home base, app lock, encryption on the device. Nothing else. |
| Who it is for | Public release, open source (MIT). |
| Bundle ID | `tech.loable.coinbree` |
| Budgets | Not in version 1. On the Later list. |
| Cleared mark | Dropped. Not shown, not stored, not imported. |
| Tapping a name in the entry sheet | Fills in the fields. Save is a separate tap. |
| Transfers between currencies | Allowed, with two amounts. |
| New installs | Start with a short starter list of categories. |
| Relay | None in version 1. Direct connections only. |
| Linking devices | By QR code, in either direction. The typed key is the fallback when no camera is involved. |
| Sync key length | 128 bits, 28 characters as text. |
| First run | Asks "Do you already use CoinBree on another device?" There is no sync switch; the key is created on the first "Add a device". |
| Encryption on the device | In the MVP. The database (SQLite3MultipleCiphers) and every sync log entry are encrypted. |
| Desktop home base | In the MVP. Closing the window hides the app to the tray or menu bar and it keeps syncing. |
| Cloud backups | CoinBree's data and keys are excluded from iCloud and Google device backups. |
| QR scanning | `camera` with `zxing2`, not `mobile_scanner`, which bundles Google ML Kit on Android. |
| Backup in the MVP | None. Sync is the backup; the backup file comes in version 1. |
| App lock | In the MVP, on every platform. The device's own biometrics or screen lock where it has them, otherwise a local password. The password is never synced. |
| Mac distribution | Notarised direct download, not the Mac App Store. |
| Platforms in the MVP | Android, iPhone and iPad, Mac. Windows and Linux come in version 1 (Phase 7). |
| How the work is done | Test first, 100% line coverage of non-UI code, a review task behind every task. |
| When the MVP is done | Phase 4 passed, then two weeks of daily use beside PocketMoney with matching balances and nothing lost or duplicated. |
| Sync key check characters | A weighted sum modulo 1021, not a hash. A hash lets about one typo in 1,024 through; the weighted sum rejects every single wrong character. Decided 2026-11-29. |
| Merge rule ties | When `hlc` and `by` are equal, the row's content decides. This closes the case of one PocketMoney file imported on two devices with different categories. Decided 2026-11-29. |
| Secure storage on macOS | The login keychain (`usesDataProtectionKeychain: false`), kept on this device and not synchronised. The data protection keychain needs a signing team in every build, development builds included (the Phase 0 spike got error -34018 without one). Decided 2026-11-29. |
| Order of Phases 0 to 2 | Phases 1 and 2 go ahead while the Phase 0 and Phase 1 device checks wait for the owner. Those two exits gate Phase 3 (sync) instead. Decided 2026-11-29. |
| Device checks at the end | Every device check, phase exit, trial and release check waits until all implementation is done; phases still follow one another through their implementation and review tasks. Decided 2026-11-30, replacing the row above for Phase 3 onwards. |
| Backup file format | Plain JSON, not encrypted. Before exporting, the app warns: "This file is not encrypted. Anyone who has it can read your records. Keep it somewhere safe." Decided 2026-12-01. |
| What the backup holds | Accounts, categories and transactions (and currencies from Phase 6). Linked-device rows are left out: they belong to a sync key, not to the data. Decided 2026-12-01. |
| Backup and CSV file names | `coinbree-backup-YYYY-MM-DD.json` and `coinbree-transactions-YYYY-MM-DD.csv`. Decided 2026-12-01. |
| Saving a backup or CSV | Desktops use the system save dialog (`file_selector`). Phones hand the file to the system share sheet with `share_plus`, pinned to an exact version, and the temporary copy is deleted right after. Decided 2026-12-01. |
| CSV columns | One row per transaction, newest first: date, kind, name, amount, currency, account, to_account, to_amount, to_currency, category. Amounts are positive decimals with `.`; the kind gives the direction. Deleted transactions are left out. A name starting with `=`, `+`, `-` or `@` gets a leading `'` so a spreadsheet does not run it. Decided 2026-12-01. |
| Backup reminder | Home shows "Back up your data" when there is at least one transaction and either no backup was ever made and the first transaction is more than 14 days old, or the last backup is more than 30 days old and something changed since. Later hides it for 7 days. Decided 2026-12-01. |
| Restoring on a new install | The first-run question gets a fourth choice, "Restore from a backup file". Like linking and importing, it adds no starter list. Decided 2026-12-01. |
| Where the main currency lives | In the synced `currency` table (code, rate, main), not in a local setting. After a sync conflict the latest row marked main wins and the others count as not main. Decided 2026-12-01. |
| The first main currency | The currency of the oldest account, chosen automatically the first time the feature is used. Decided 2026-12-01. |
| Changing the main currency | Clears every typed-in rate, because rates are relative to the old one; the app says so first. Decided 2026-12-01. |
| A currency with no rate | Left out of the combined total. Home shows the combined total for the currencies with rates and, under it, one line per remaining currency with "no rate". Decided 2026-12-01. |
| PocketMoney changeRate | Same direction as CoinBree's rate: main-currency units per one unit. Imported as typed; the currency with rate 1 becomes main. Checked by the owner, 2026-12-01. |
| Report periods | This month, Last month, Last 3 months, This year, Last 12 months. Income against spending always shows the last 12 months. Decided 2026-12-01. |
| Spending by name | The 20 names with the highest total in the period, plus one row "Everything else". Decided 2026-12-01. |
| Rate limits | Above zero, at most 10 digits after the decimal point. Decided 2026-12-01. |
| Windows and Linux minimums | Windows 10, 64-bit. Linux: Ubuntu 22.04 LTS or later on x86-64, which is also where the Linux checks run. Decided 2026-12-01. |
| A Linux desktop with no tray | Treated as having none when XDG_CURRENT_DESKTOP contains GNOME, unless COINBREE_TRAY=1 is set. Then closing the window keeps the app running and says "CoinBree is still running. Open it again to see it." Decided 2026-12-01. |
| Keys on Linux with no secret service | Kept in a file in the app's data folder, readable only by the user (0600), and Settings says so. Once that file exists the app keeps using it, even if a secret service appears later. Decided 2026-12-01. |
| Linux system packages | libsecret and an app-indicator library are needed at run time and listed in README.md; the Phase 8 AppImage bundles what it can. Decided 2026-12-01. |
| Screens on Windows and Linux | As on macOS: the content is covered when the window loses focus; no capture blocking. Decided 2026-12-01. |
| First public version | 1.0.0, build 1 (version: 1.0.0+1 in pubspec.yaml), set as the last step before release. Decided 2026-12-01. |
| Release accounts | Apple Developer Program, Google Play Console and a Windows code signing certificate: none ready yet (2026-12-01). Each platform's packaging waits for its account. |
| Public contact | An address made for the project, not a personal one, and the only contact detail anywhere. Not chosen yet: the texts carry CONTACT_EMAIL_TBD, and nothing is published while it remains. Decided 2026-12-01. |
| Where the privacy policy lives | docs/privacy-policy.md in the public repository, linked from the stores by its public URL. Decided 2026-12-01. |
| Windows package | An MSIX package built with the msix package as a pinned dev dependency, signed with the owner's certificate. Decided 2026-12-01. |
| Linux package | An AppImage for x86-64. Decided 2026-12-01. |
| Beta channels | TestFlight for iOS, the Play Console's open testing track for Android, and pre-release downloads on the repository's releases page for the three desktops. Decided 2026-12-01. |
| Signing material | On the owner's machine and in the owner's password manager, never in the repository; build scripts read it from git-ignored files or environment variables. Decided 2026-12-01. |
| Store category and rating | Finance; no user-generated content; no data collected. Decided 2026-12-01. |
| Android sync after backgrounding | Raised with flutter_pear rather than worked around in CoinBree; fixed in flutter_pear 0.4.15, which CoinBree pins. Decided 2026-11-30, verified 2026-12-01. |
| Two flutter_pear apps on one Mac | Raised with flutter_pear; fixed in 0.4.15 (a store per app). Decided 2026-11-30, verified 2026-12-01. |
| Sync with no internet | Not tested in Phase 0; left to the Phase 3 device check with the real app. Decided 2026-11-30. |
| Reading window | Logs are read in parallel windows of 64; a ranged read in flutter_pear is not needed for v1 (Phase 0 measured about 21 s for 5,040 entries on mobile data). Decided 2026-12-01. |
| Hands-on device checks | Not run: the owner chose to skip the device checks that need a person (scanning QR codes, tapping on the iPhone or Mac, Touch ID or Face ID, reading screens): sync with the real app (Phase 3), the app lock (Phase 4), backup and restore (Phase 5) and insights and rates (Phase 6). Their behaviour is covered by the widget and unit tests and by the automated three-device runs of Phase 0. Decided 2026-12-01. |
| Long tests | Not run: the owner chose to drop tests that take hours, days or weeks of waiting. The phone closed for eight hours (Phase 0), the two-week trial beside PocketMoney (MVP 1) and the two-week public beta (Phase 8) are closed without running. MVP 1 is done when Phase 4's exit checks pass; release follows Phase 8's other checks. Decided 2026-12-01, replacing the trial part of "When the MVP is done". |

Nothing is open. The plan is locked for MVP 1. New questions raised by Phase 0 are added here.

## Risks

| Risk | Effect | Response |
|---|---|---|
| flutter_pear is pre-1.0 | Its API can change, and device bugs are still being found | Pinned to an exact version. It has been measured on real iPhones and Android phones already; Phase 0 repeats that with CoinBree's flows. The library is ours to fix. |
| Reading a log is one round trip per entry | A first sync across the internet takes minutes | Imports and snapshots are batched, reads run in parallel, progress is shown, and Phase 0 decides whether flutter_pear needs a ranged read. |
| The MVP has no backup file | A mistaken deletion or a sync fault reaches every device | Accepted by the owner for the MVP: every linked device is a full copy. Undo covers the moment after a mistake. Phase 5, first after the MVP, adds the backup file. |
| Two devices are rarely open at the same moment | Users think sync is broken | Honest status line, a "last synced" time per device, and guidance to leave a desktop running. |
| Strict NATs block direct connections, and there is no relay | Some device pairs never connect on some networks | A desktop at home that both phones reach still carries changes between them. Self-hosted relay after version 1. Pairs that could not connect, measured in Phase 0: two phones on mobile data with the same carrier never connected (0 of 5); an iPhone on mobile data reached an Android phone on home Wi-Fi in 2 of 5 joins and the reverse in 3 of 5. A Mac at home and a phone on mobile data connected in 4 and 5 of 5 when the Mac joined first; when the phone on mobile data joined first, a Mac joining about 30 s later got no connection in two minutes, so the device on mobile data must be the one that dials. |
| The public DHT bootstrap nodes are unreachable | No discovery | Outside our control. Data stays usable offline; sync resumes when they return. |
| A user loses every device with no export | Data is gone | Backup reminders from Phase 5, and plain wording when the first device is linked. |
| Windows and Linux are first built after the MVP | Something in the MVP design does not carry over | Every package chosen supports both, and the design avoids anything specific to the MVP platforms. Phase 7 repeats every MVP check there. |
| A Linux desktop has no secret service and no tray | Keys sit in a file beside the data; no tray icon | Both are detected and stated plainly in the app. Launching CoinBree again shows the window. Handled in Phase 7. |
| 100% coverage and a review behind every task slow the work | The MVP takes longer | Accepted by the owner: the app holds financial records and syncs them between devices. |
| A device has no biometrics API the app can use (Linux today) | No biometric unlock there | The local password covers it. Revisit if Flutter gains Linux support. |
| PocketMoney changes its file format | Import breaks for newer libraries | The importer checks for the tables and columns it needs and stops with a clear message if they are missing. |
| Real financial data leaks into the public repository | Personal data is published | `data/` is ignored, tests use invented data, and Phase 2 and Phase 8 each carry a check. |
| The app download is large (flutter_pear's iOS runtime alone is tens of MB) | Slower installs | Accepted. Measured at Phase 8. |
