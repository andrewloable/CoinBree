# CoinBree product plan

Status: **locked for MVP 1 on 2026-11-28.** Nothing here is built yet except the project
scaffold and the brand assets. Changes to the MVP scope go through the Decisions table in
[03-roadmap.md](03-roadmap.md).

## What CoinBree is

CoinBree is a personal finance tracker for iOS, Android, Windows, macOS and Linux. You record
what you spend and earn, and the app shows where your money goes. Your data lives on your own
devices and syncs directly between them. There are no ads, no accounts to sign up for, and no
CoinBree server.

The reference point is [PocketMoney](https://www.pocketmoney.com/). It does a great deal:
investments, invoicing, bank downloads, budgets with periods and allocations, custom report
queries. Most of that goes unused from day to day. What people actually do, every day, is write
down an amount and a name. CoinBree is built around that.

## Principles

1. **Entry takes seconds.** Recording an expense is amount, name, save. Everything else is
   remembered from last time.
2. **Nothing is required that people skip.** A category is optional.
3. **You see it before it is saved.** The app fills in what it remembers, and nothing is
   recorded until you confirm.
4. **One obvious way.** No setting changes how the core flow behaves. Fewer features, each
   finished.
5. **Your data stays yours.** It is stored encrypted on your devices and travels only between
   them, encrypted on the way. It is kept out of cloud backups.
6. **Works offline, always.** Every screen works with no network. Sync catches up later.
7. **Honest about sync.** The app always shows whether your devices are in step, and says
   plainly when they are not.

## What we keep from PocketMoney, and what we drop

| PocketMoney feature | CoinBree v1 | Why |
|---|---|---|
| Accounts (bank, card, cash, savings, assets) | Keep, simplified | Needed to know balances. No folders, no custom icons. |
| Income, expense, transfer | Keep | The core of the app. |
| Transaction name | Keep, and make it the centre | It is the one thing people always know about a transaction. |
| Categories | Keep, optional, one list | No separate income list, no sub-levels. |
| "Include in total" per account | Keep | Lets a loan or an asset sit beside everyday money without distorting the total. |
| Multiple currencies | Keep, simple | A currency per account in the MVP. A typed-in rate and one combined total follow in version 1. No online rates. |
| Reports | Keep, fixed set, after the MVP | Three built-in views instead of a query builder. |
| Password, Face ID, Touch ID | Keep | App lock on every platform, using the device's own biometrics or screen lock, or a local password where the device has neither. |
| Sync and backup | Replace | Peer to peer with a sync key, plus file export. No iCloud or Dropbox. |
| Import of an existing PocketMoney library | Add | So years of history are not left behind. |
| Budgets | Later | Not needed to prove the app. |
| Recurring transactions and bills | Later | Not needed to prove the app. |
| Receipts, photos | Later | Possible over the same P2P stack once the core is stable. |
| Notes, payee, splits, cleared marks, cheque numbers, value dates | Drop | Each one adds a field to every entry. |
| Automatic bank downloads | Never | Needs a paid aggregator and a server. |
| Stocks and investments | Never | A different product. |
| Invoicing, clients, taxes, business features | Never | A different product. |
| GPS suggestions | Never | Privacy cost is higher than the benefit. |
| Ads, subscriptions | Never | The reason this app exists. |

## Core concepts

There are three things a user creates.

- **Account**: a place money sits. It has a name, a type (cash, bank, savings, card, asset,
  other), a currency and an opening balance. It can be left out of the total, and archived when
  it is no longer used. An account that has transactions is never deleted, only archived. The
  balance is always calculated from the opening balance and the transactions, never typed in or
  stored.
- **Transaction**: an expense, an income, or a transfer between two accounts. It has an amount,
  a name, an account, a date and, optionally, a category.
- **Category**: an optional label, such as Food or Utilities. One list serves both expenses and
  income. It has a name and a colour. Deleting a category leaves its transactions in place, with
  no category.

The **name** is what the user calls the transaction: "Groceries", "Electric bill", "Salary".
Names are not set up in advance. The app learns them from what has been entered.

## The entry flow

This is the part of the app that has to be better than everything else.

### Why it is built around the name

People reuse a small set of names for most of what they record: the same shops, the same bills,
the same salary. So most of the time the right name is one tap away, and that name already
tells the app the likely category and account.

### On a phone

```
┌──────────────────────────────┐
│  Expense │ Income │ Transfer │   <- starts on Expense
│                              │
│            ₱ 250.00          │   <- amount, typed first
│                              │
│  Name                        │   <- tap to type a new one
│  Groceries   Lunch   Fuel    │   <- your usual names: tap one to fill in
│  Coffee   Parking   More…    │
│                              │
│  Cash ▾   Today ▾   Food ▾   │   <- filled from the name, tap to change
│                              │
│  ┌────────────────────────┐  │
│  │          Save          │  │
│  └────────────────────────┘  │
│   1   2   3                  │
│   4   5   6                  │
│   7   8   9                  │
│   .   0   ⌫                  │
└──────────────────────────────┘
```

1. Tap the **+** button. It is on every main screen. The entry sheet opens with the number pad
   already showing.
2. Type the amount.
3. Tap a name. The sheet fills in that name's usual account and category.
4. Check them, and tap **Save**.

That is four actions for the common case. Nothing is recorded until Save is tapped. After
saving, a short confirmation appears with an **Undo** button.

For a name that has not been used before: tap the Name field, type it, and tap Save.

The rules that make this work:

- **A name remembers its category, account and direction** from the last time it was used.
  Tapping "Salary" switches the sheet to Income and selects the account salary usually goes to.
  Only incomes and expenses are remembered this way; transfers are not offered as names.
- **Before a name is chosen**, the account is the one used last and there is no category.
- **Tapping a name never saves by itself.** A remembered account can be wrong, and a wrong
  account quietly gives a wrong balance. The user always sees the account before confirming.
- **The amount is never filled in for you.** The same name rarely has the same amount twice.
- **Names are ordered by how often and how recently they are used.** Typing in the Name field
  filters the list.
- **Category is optional.** If the name has no usual category, the transaction is saved with
  none. "No category" is a normal value, shown as such in lists and reports. Each time the
  app starts, a named transaction with no category (or a deleted one) gets the name's usual
  category once the name has one; Categories can also do this on demand, after a preview.
- **The date defaults to today.**
- **Transfer** asks for the two accounts; a name is optional. If the accounts have different
  currencies, the sheet asks for both amounts: what left one account and what arrived in the
  other.
- **Editing** a transaction opens the same sheet with the values filled in, and a Delete button.
  A deletion can be undone for a few seconds, like a save.

### On a desktop

The same sheet opens as a small dialog, driven from the keyboard:

1. Press **Ctrl+N** (Cmd+N on macOS).
2. Type the amount, then press **Tab**.
3. Type the first letters of the name and press **Enter**. This accepts the best match and
   fills in its account and category.
4. Press **Enter** again to save.

## Screens

Four destinations: a bottom bar on phones, a side rail on tablets and desktops.

| Screen | What it shows |
|---|---|
| **Home** | The total, the balance of each account, this month's income and spending, and the latest transactions. Rarely used accounts are folded away under "More accounts". |
| **Transactions** | Every transaction grouped by day, loaded as you scroll. Search by name, and filter by account, category and date range. |
| **Insights** | Spending by category (with "No category" as its own slice), spending by name, and income against spending over the last months. |
| **Settings** | Accounts, categories, currencies and rates, sync, app lock, import, export. |

The MVP has Home, Transactions and Settings. Insights arrives with version 1.

Plus three flows:

- **First run** asks one question, "Do you already use CoinBree on another device?"
  - **Yes, link this device** opens QR linking. The device receives everything from the other
    one.
  - **No, this is my first** asks for a currency and a name for the first account, then lands
    on Home. It comes with a short starter list of about ten categories that can be renamed or
    removed: Food, Groceries, Transport, Bills, Housing, Health, Shopping, Leisure, Income and
    Other.
  - **Import from PocketMoney** brings a library in.

  Linking and importing bring their own data and add no starter list.
- **Sync**: link a device by QR code, see the list of your devices, and show or enter the sync
  key as text when a QR code cannot be used.
- **Import from PocketMoney**: choose the library file, see a summary of what will be imported,
  confirm. Details in [04-pocketmoney-import.md](04-pocketmoney-import.md).

### Totals and currencies

- Each account has one currency.
- **In the MVP**, Home shows one total per currency.
- **In version 1**, the first currency chosen is the main currency. For any other currency the
  user types in a rate once, and can change it at any time. Home then shows one total in the
  main currency using those rates. No rates are fetched from the internet.
- Accounts with "include in total" turned off still show their own balance but are left out of
  the total.
- Reports total each currency on its own and never add amounts of different currencies
  together.

## Sync, as the user sees it

**The first device.** The app works immediately with no setup and no network. There is no sync
switch to turn on: a device is either linked to others or it is not. The sync key is created
quietly the first time "Add a device" is chosen. Because a second device always joins by
linking, two devices can never end up with two different keys by accident.

The first time two devices sync, a progress line shows how much has arrived; across the
internet a long history can take a few minutes.

**Adding a device: scan a QR code.** Devices are linked by QR code. There are two directions,
so it works whichever device has the camera:

- **The new device can scan** (a phone or tablet). On a device that is already set up, open
  Sync and choose "Add a device". It shows a QR code. On the new device choose "Link to my
  other device" and scan it.
- **The new device cannot scan** (a desktop). The new device shows a QR code instead. On a
  phone that is already set up, open Sync, choose "Add a device" and scan the desktop's
  screen. The phone hands the sync key over directly, and the desktop joins.

Either way the new device is linked in one scan, with nothing to type.

**When no camera is involved**, for example linking one desktop to another, the sync key can be
shown as text and typed or pasted: 28 characters such as
`7K3M-9QXT-2B4D-HN6W-RJ8P-5VCA-0EZY`. The app checks it for typing mistakes before using it.

When another device with the same key is reachable, the two exchange everything. If the new
device already has entries of its own, they are kept: the two sets are merged and nothing is
overwritten.

**Day to day.** Changes made on one device appear on the others while both apps are open and
online. A small status line shows the state:

- "In sync with 2 devices"
- "Looking for your devices"
- "Offline. Changes are saved here and will sync later."

**The limits, stated plainly in the app.**

- Two devices sync only while both have CoinBree open and are online at the same time. There is
  no server holding changes in between. Phones pause sync shortly after the app goes to the
  background. A desktop acts as a home base that the other devices catch up with: closing
  CoinBree's window there hides it to the tray or menu bar, and it keeps syncing until it is
  quit.
- The sync key is the only thing that links your devices. Anyone who has it can read and change
  your data. It is shown only on request and never leaves the device on its own.
- **Your other devices are your backup.** Every linked device holds a full copy, so losing one
  device loses nothing. The key by itself restores nothing: if every device is lost, the data is
  lost. Sync also copies mistakes, so a deleted entry is deleted everywhere. A backup file that
  guards against both arrives in version 1. CoinBree's data is deliberately kept out of iCloud
  and Google device backups, so a restored or replaced phone starts empty and is linked again
  by QR code.
- If a device is lost, the user creates a new sync key on a device they still have and links
  the others to it again. The lost device can no longer take part.
- A device belongs to one set of devices at a time. Linking a device that is already linked
  elsewhere moves it: its entries are kept and merged in, and it stops syncing with the old set.
  The app says so before doing it.
- The device list shows each device and when it was last seen. There is no "remove this device"
  button: a device is cut off by changing the key.
- Some networks block direct connections between two devices. Section "Reaching each other" in
  [02-architecture.md](02-architecture.md) covers what happens then.

## App lock

CoinBree is locked on every platform. It uses whatever the device already trusts, and falls
back to a password only where the device offers nothing.

| Device | Unlocks with |
|---|---|
| iPhone, iPad | Face ID or Touch ID, or the device passcode |
| Android | Fingerprint or face, or the device PIN, pattern or password |
| Mac | Touch ID, or the Mac login password |
| Windows | Windows Hello: face, fingerprint or PIN |
| Linux, and any device with none of the above set up | A local password chosen in CoinBree |

- **On by default where the device can do it.** If the device has biometrics or a screen lock,
  CoinBree uses it from the first launch, with nothing to set up. It can be turned off in
  Settings.
- **A local password only when needed.** On a device with no biometrics and no screen lock, the
  app asks the user to choose a password for CoinBree.
- **The lock belongs to the device.** The lock setting and the local password are never synced.
  Each device has its own, and one device's password is unknown to the others.
- **When it locks.** On launch, and after the app has been in the background for a time the
  user can choose. While locked, nothing is shown, including in the app switcher.
- **Extra care for the key.** Showing the sync key or linking a new device asks for an unlock
  first, even if the app is already open.
- **A forgotten local password cannot be recovered.** The way back is to erase CoinBree's data
  on that device and link it again by QR code; the data returns from the other devices.

The lock guards the screens. Separately, the database and the sync logs are encrypted on the
device, with keys held in the device's secure storage, so another program or a copy of the
files reveals nothing.

A note on passkeys: a passkey signs you in to a website or a server, and CoinBree has neither.
What protects a passkey on your device is the same biometric or screen lock that CoinBree uses
here, so the protection is the same without needing a server.

## Scope

### MVP

The MVP does one job: record income and expenses and keep track of them, on every device. It
runs on **Android, iPhone and iPad, and Mac**.

- Income and expense entry through the entry sheet built around names, with undo
- Several accounts, each with a currency and its own balance, and transfers between them
- Optional categories, with a short starter list
- Home (balances, this month's income and spending, latest entries) and Transactions (search
  and filters)
- Import of a PocketMoney library
- Peer to peer sync: devices linked by QR code, device list, sync status
- A Mac that keeps syncing from the menu bar after its window is closed
- App lock on every platform: device biometrics or screen lock, otherwise a local password
- Data encrypted on the device and kept out of cloud backups
- Light and dark themes
- English only, with number and date formats following the device

### Version 1, the public release

Everything in the MVP, plus:

- Export to a full backup file and import from it, and export to CSV
- Insights: three fixed views
- A typed-in rate per currency and one combined total
- Windows and Linux, including Windows Hello and the tray on both
- Store listings, signing and packaging for each platform

### Later

- Budgets
- Recurring transactions
- Suggested categories for past transactions that have none, based on their names
- Receipt photos
- Import from other apps (CSV mapping)
- More languages
- Home screen widget for quick entry on phones
- Starting the desktop app automatically at sign-in

### Not planned

Bank connections, investments, invoicing, split transactions, shared budgets between different
people, a web app, any kind of account system.

## How we will know it works

- A new user records their first expense within one minute of opening the app.
- A returning user records an expense in four actions and under five seconds.
- An imported PocketMoney library shows the same balance for every account as PocketMoney does.
- Two devices with the same key show the same balances after both have been open and online.
- Two devices edited while offline converge to the same data once they connect, with no
  duplicated or lost transactions.
