# CoinBree brand guide

![CoinBree logo](png/logo.png)

## The idea

**Coin** plus **breeze**. Keeping track of money should feel light and quick, not like
bookkeeping. The mark is a breeze that curls around a coin and carries it along.

- **Tagline:** Money tracking that's a breeze.
- **Supporting line:** No ads. No servers. Just your devices.
- **Name:** always written `CoinBree`, one word, capital C and capital B.

## Voice

Plain, calm and short. Say what happened and what to do next. No exclamation marks, no finance
jargon, no guilt about spending.

| Instead of | Write |
|---|---|
| Synchronisation failure occurred | Can't reach your other devices right now. Changes are saved here. |
| Import completed with warnings! | Imported 1,204 transactions. 1 could not be read and was skipped. |
| Transaction successfully created | Saved. |

## Colour

| Name | Hex | Use |
|---|---|---|
| Breeze Teal | `#0E9C9A` | Primary. Buttons, links, the mark on light backgrounds. |
| Bright Teal | `#3DDBC8` | Primary on dark backgrounds. |
| Deep Ink | `#0B2F3A` | Text, dark surfaces. |
| Coin Gold | `#FFC233` | The coin. Small accents only, never text. |
| Deep Gold | `#F29A0B` | Shading on the coin. |
| Paper | `#F6FBFA` | Light background. |
| Income Green | `#1FAF6B` | Income amounts. |
| Expense Coral | `#E5484D` | Expense amounts, warnings. |

Gradients: the icon uses `#12A6A1` to `#09465A`, top left to bottom right. Banners use
`#0E5364` to `#0B2F3A`.

Income and expense are never told apart by colour alone. Amounts also carry a sign or a label.

In the app, the Material colour scheme is seeded from Breeze Teal
(`ThemeData(colorSchemeSeed: ...)` in `lib/main.dart`).

## Type

- **Logo:** Nunito ExtraBold (SIL Open Font License, in [fonts/](fonts/)). The logo files
  contain outlines, so no font is needed to display them.
- **App:** the platform's own system font. Amounts use tabular figures so columns of numbers
  line up.

## Assets

Vector sources are in [svg/](svg/), rendered copies in [png/](png/).

### App icon

| File | Use |
|---|---|
| `icon` | Full-bleed square, no transparency. iOS and store listings. Also `icon-512`. |
| `icon-rounded` | Rounded square with a margin. macOS, Windows, Linux, documents. Also at 512, 256, 128, 64, 48, 32 and 16 px. |
| `icon-android-background`, `-foreground`, `-monochrome` | The three layers of the Android adaptive icon. |

![App icon](png/icon-rounded-256.png)

### Logo

| File | Use |
|---|---|
| `logo` | Mark and wordmark side by side, for light backgrounds. |
| `logo-white` | The same, for dark backgrounds (transparent). |
| `logo-on-night` | The same, on the dark gradient. |
| `logo-stacked` | Mark above wordmark, for square spaces. |
| `mark`, `mark-white` | The mark alone. |
| `mark-mono-ink` | One-colour mark, for stamps and single-colour print. |
| `wordmark`, `wordmark-white` | The name alone. |

![Logo on dark](png/logo-on-night.png)

### Banners

| File | Size | Use |
|---|---|---|
| `banner-social-1200x630` | 1200 × 630 | Link previews (Open Graph), social posts. |
| `banner-github-1280x640` | 1280 × 640 | Repository social preview. |
| `banner-play-1024x500` | 1024 × 500 | Google Play feature graphic. |
| `banner-readme-1600x480` | 1600 × 480 | README header. |

![Banner](png/banner-social-1200x630.png)

## Using the logo

- Keep clear space around the logo equal to the height of the coin.
- Smallest sizes: 24 px tall for the mark, 120 px wide for the full logo.
- Use `logo` on light backgrounds and `logo-white` on dark ones. On a photo or a busy
  background, use `logo-on-night`.
- Do not recolour, stretch, rotate, outline or add effects. Do not separate the coin from the
  breeze lines.

## Regenerating

Everything is drawn by [build.py](build.py). Change a colour or a shape there, then run it from
the repository root:

```sh
pip install fonttools
python3 branding/build.py            # rewrites svg/ and png/
python3 branding/build.py --install  # also rewrites the launcher icons in
                                     # android/, ios/, macos/ and windows/
```

It needs ImageMagick (`magick`) and Chrome or Chromium to turn the SVGs into PNGs. Set the
`CHROME` environment variable if Chrome is not in the default macOS location.

## Screenshots

Store screenshots are made only from invented demo data, never from a real library:

```sh
flutter run --dart-define=COINBREE_DEMO=true -d <device>
```

Run it on a device with no CoinBree data (uninstall first, or use a fresh simulator). The demo
data (three accounts and about 120 transactions over the last 90 days) is added only when the
database has no account, and only in a debug or profile build; a release build ignores the
flag.

