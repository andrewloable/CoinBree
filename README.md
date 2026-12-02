![CoinBree: money tracking that's a breeze](branding/png/banner-readme-1600x480.png)

# CoinBree

**Money tracking that's a breeze.** No ads. No servers. Just your devices.

CoinBree is a personal finance tracker for iOS, Android, Windows, macOS and Linux. You write
down what you spend and earn, and it shows where your money goes. Your data stays on your own
devices and syncs directly between them, peer to peer.

> **Status: plan locked, nothing built yet.** The project is scaffolded and branded, and the
> plan for the first milestone is agreed. The app itself is still a placeholder screen.
> Everything under "What it will do" is planned, not built. The first milestone, MVP 1, does one
> job: record income and expenses and keep track of them on every device. It runs on Android,
> iPhone, iPad and Mac. Windows and Linux follow in version 1.

## Why

Finance apps tend to grow until recording a coffee takes six fields. CoinBree goes the other
way. It takes [PocketMoney](https://www.pocketmoney.com/) as its reference and keeps only what
gets used every day: an amount and a name. That is the part CoinBree makes fast.

## What it will do

- **Record a transaction in a few taps.** Tap +, type the amount, tap a name, tap Save. The
  name remembers its usual category and account, so there is nothing else to fill in, and you
  see where it is going before it is saved.
- **Categories when you want them.** A category is optional. Uncategorised spending is shown
  honestly instead of being forced into a box. Once a name has a usual category, its older
  uncategorised transactions get it the next time the app starts.
- **Accounts and transfers.** Cash, bank, savings, cards. Balances are always calculated, never
  typed in.
- **More than one currency.** Each account has its own currency.
- **Bring your history.** Import an existing PocketMoney library, transfers included.
- **Sync without a server.** Your devices exchange changes directly. See below.
- **Locked on every device.** Face ID, Touch ID, fingerprint or Windows Hello where the device
  has them, and a local password where it does not. The password never leaves the device.
- **Encrypted where it is stored.** The database and the sync logs are encrypted on each device,
  and kept out of iCloud and Google backups.
- **A desktop as home base.** Close the window and CoinBree stays in the tray or menu bar,
  syncing, so your phones always have something to catch up with.

Those make up the MVP. The public version 1 adds:

- **Take it with you.** Export to a full backup file or to CSV.
- **See where it goes.** Spending by category, spending by name, and income against spending by
  month.
- **One total across currencies.** You type in the rate; nothing is fetched from the internet.

What it leaves out on purpose: ads, subscriptions, sign-up, bank connections, investments,
invoicing.

## How sync works

There is no CoinBree server and no account.

1. The first time you add a device, the app creates a **sync key** that only your devices will
   hold. There is nothing to switch on.
2. Link another device by **scanning a QR code**. Either device can show the code and the other
   scans it, so a desktop with no camera links as easily as a phone. With no camera at all, the
   key can be typed instead: 28 characters.
3. Devices with the same key find each other and exchange changes directly, over an encrypted
   connection.

Each device first proves it holds the key, so nobody else can join in. Everything works offline
and catches up later.

Every linked device holds a full copy, so your other devices are your backup. The honest limits:
two devices sync only while both have the app open and online at the same time, and the key by
itself restores nothing if every device is lost. Sync is built on
[flutter_pear](https://pub.dev/packages/flutter_pear), a Flutter plugin for the Pear P2P stack.

## Platforms

| Platform | Minimum | When | Distribution planned |
|---|---|---|---|
| Android | Android 10 | MVP 1 | Play Store, APK |
| iOS, iPadOS | iOS 15 | MVP 1 | App Store |
| macOS | macOS 12 | MVP 1 | Notarised download |
| Windows | Windows 10, 64-bit | Version 1 | Installer |
| Linux | Ubuntu 22.04 LTS or later, x86-64 | Version 1 | AppImage |

## The plan

| Document | What it covers |
|---|---|
| [Product plan](docs/01-product-plan.md) | What the app does, the entry flow, the screens, what is in and out of version 1 |
| [Architecture](docs/02-architecture.md) | Stack, data model, how peer to peer sync works, security, platform requirements |
| [Roadmap](docs/03-roadmap.md) | The MVP and version 1 phases with exit checks, decisions, risks |
| [PocketMoney import](docs/04-pocketmoney-import.md) | The PocketMoney library format and how it is imported |

## Brand

<img src="branding/png/icon-rounded-256.png" alt="CoinBree app icon" width="128">

**Coin** plus **breeze**: a breeze that curls around a coin and carries it along.

![CoinBree logo](branding/png/logo.png)

| Colour | Hex | Use |
|---|---|---|
| Breeze Teal | `#0E9C9A` | Primary |
| Bright Teal | `#3DDBC8` | Primary on dark backgrounds |
| Deep Ink | `#0B2F3A` | Text, dark surfaces |
| Coin Gold | `#FFC233` | The coin, small accents |

The icon, logo variants and banners are in [branding/](branding/) as SVG and PNG. The
[brand guide](branding/README.md) covers usage, voice and how to regenerate them.

## Build and run

Needs Flutter 3.50 or newer.

```sh
flutter pub get
flutter run            # pick a device, or add -d macos / -d windows / -d linux
flutter analyze
flutter test
```

## Privacy

CoinBree collects nothing. There is no analytics, no telemetry, no update check and no server
to send anything to. Your records are encrypted on each device, travel only between your own
devices, and are excluded from iCloud and Google device backups.
The full [privacy policy](docs/privacy-policy.md) says exactly what is stored, what is sent, and
what the public network can see.

If you work on this repository with your own finance files, keep them in `data/`. That folder is
git-ignored, and real data must never be committed, used in tests or shown in screenshots.

## Licence

MIT. See [LICENSE](LICENSE). The Nunito font used for the logo is under the SIL Open Font
License, see [branding/fonts/OFL.txt](branding/fonts/OFL.txt).
