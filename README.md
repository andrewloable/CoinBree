![CoinBree: money tracking that's a breeze](branding/png/banner-readme-1600x480.png)

# CoinBree

**Money tracking that's a breeze.** No ads. No accounts. No servers. Just your devices.

[![Licence: MIT](https://img.shields.io/badge/licence-MIT-0E9C9A.svg)](LICENSE)
[![Built with Flutter](https://img.shields.io/badge/built%20with-Flutter-02569B.svg)](https://flutter.dev)
![Platforms: Android, iOS, iPadOS, macOS](https://img.shields.io/badge/platforms-Android%20%7C%20iOS%20%7C%20iPadOS%20%7C%20macOS-0B2F3A.svg)
![Collects nothing](https://img.shields.io/badge/data%20collected-none-FFC233.svg)

CoinBree is a free, open source personal finance tracker. You write down what you spend and
earn, and it shows where your money goes. Your records are encrypted on your own devices and
sync **directly between them, peer to peer**. There is no CoinBree cloud to sign up for, to
trust, or to shut down.

<p align="center">
  <img src="docs/store/screenshots/ios-phone/light-1-home.png" alt="Home: the total across accounts, this month's money in and out, and each account" width="24%">
  <img src="docs/store/screenshots/ios-phone/light-2-entry.png" alt="The entry sheet: an amount, name chips, account, date and category" width="24%">
  <img src="docs/store/screenshots/ios-phone/dark-4-insights.png" alt="Insights in the dark theme: spending by category as a donut chart" width="24%">
  <img src="docs/store/screenshots/ios-phone/dark-3-transactions.png" alt="Transactions in the dark theme, grouped by day" width="24%">
</p>

<sub>Screenshots use invented demo data.</sub>

## Why CoinBree

Finance apps tend to grow until recording a coffee takes six fields, an account, and a
subscription. CoinBree goes the other way. It keeps only what gets used every day, an amount
and a name, and makes that part fast.

- **Fast.** Tap +, type the amount, tap a name, Save. The name remembers its usual account and
  category, so there is usually nothing else to fill in.
- **Private by design.** No analytics, no telemetry, no update checks, no ads. CoinBree collects
  nothing, because there is nowhere to send it.
- **Yours.** Every linked device holds a full copy. Export a backup or CSV whenever you like.
  The code is MIT licensed.

## Features

**Recording**

- Expenses, income and transfers between accounts, including between currencies.
- Name chips ordered by how often and how recently you use them.
- Categories are optional. A name's usual category is filled in as you type, and older
  transactions left blank get it automatically the next time the app starts.
- A built-in number pad, and a Close button whenever you change your mind.

**Seeing where it goes**

- Home shows the total across accounts, this month's money in and out, and what is left, or
  "Over by" in red when spending passes income.
- Insights: spending by category, spending by name, and income against spending by month, with
  the year so far saved or overspent.
- One combined total across currencies, using exchange rates you type in. Nothing is fetched
  from the internet.

**Keeping it safe**

- An app lock with Face ID, Touch ID, fingerprint or your screen lock, or a local password
  that never leaves the device.
- The database and sync logs are encrypted on each device and kept out of iCloud and Google
  backups.
- Backup to a file you can restore anywhere, and CSV export.
- Import an existing PocketMoney library, transfers included.

**Made for everyone**

- Light and dark themes.
- Works at large system text sizes, with screen-reader labels and 48-point touch targets,
  checked by automated audits on every screen.

## How sync works

There is no CoinBree server and no account.

1. The first device creates a **sync key** that only your devices will hold.
2. Link another device by **scanning a QR code**. Either device can show it, so a desktop with no
   camera links as easily as a phone. Without a camera, type the 28-character key instead.
3. Devices with the same key find each other and exchange changes directly, over an encrypted
   connection. Each one first proves it holds the key, so nobody else can join in.

Everything works offline and catches up later. On a Mac, closing the window keeps CoinBree in
the menu bar as a home base, so your phones always have something to sync with.

The honest limits: two devices sync only while both have the app open and online at the same
time, and the key by itself restores nothing if every device is lost. Sync is built on
[flutter_pear](https://pub.dev/packages/flutter_pear), a Flutter plugin for the Pear P2P stack.

## Platforms

| Platform | Minimum | Status |
|---|---|---|
| Android | Android 10 | Working, version 0.2 |
| iPhone, iPad | iOS 15 | Working, version 0.2 |
| macOS | macOS 12 | Working, version 0.2 |
| Windows | Windows 10, 64-bit | Planned |
| Linux | Ubuntu 22.04 LTS or later, x86-64 | Planned |

Store releases are planned. Until then, build it from source.

## Build and run

Needs Flutter 3.50 or newer.

```sh
git clone https://github.com/andrewloable/CoinBree.git
cd CoinBree
flutter pub get
flutter run            # pick a device, or add -d macos
```

Want to look around without your own data? Run a debug build with invented demo data, kept in
its own storage:

```sh
flutter run --dart-define=COINBREE_DEMO=true
```

## Contributing

Bug reports, ideas and pull requests are welcome. Open an
[issue](https://github.com/andrewloable/CoinBree/issues) to discuss a change first.

Before sending a pull request, run the same check the project uses for every change:

```sh
tool/check.sh          # analyzer, all tests, and 100% line coverage outside lib/ui
```

Code outside `lib/ui/` is written test first. Never use real financial data in code, tests or
screenshots: keep your own files in `data/`, which is git-ignored.

If CoinBree is useful to you, a star on GitHub helps other people find it.

## Documentation

| Document | What it covers |
|---|---|
| [Product plan](docs/01-product-plan.md) | What the app does, the entry flow, the screens |
| [Architecture](docs/02-architecture.md) | Stack, data model, peer to peer sync, security |
| [Roadmap](docs/03-roadmap.md) | The phases, decisions and risks |
| [PocketMoney import](docs/04-pocketmoney-import.md) | The PocketMoney library format and how it is imported |
| [Privacy policy](docs/privacy-policy.md) | What is stored, what is sent, and what the network can see |

## Brand

<img src="branding/png/icon-rounded-256.png" alt="CoinBree app icon" width="96">

**Coin** plus **breeze**: a breeze that curls around a coin and carries it along. The icon, logo
and banners are in [branding/](branding/), with a [brand guide](branding/README.md).

## Licence

MIT. See [LICENSE](LICENSE). The Nunito font used for the logo is under the SIL Open Font
License, see [branding/fonts/OFL.txt](branding/fonts/OFL.txt).
