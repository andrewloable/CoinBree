# Release audit

Run on 1 December 2026 with `tool/audit_repo.sh`, on commit daae679 plus the uncommitted working
tree. The script scans every tracked file and every untracked file that is not ignored (what a
commit could pick up), binary included, and every blob in the repository's history.

## Checks and results

| Check | Result |
|---|---|
| Real data under `data/` is tracked | Nothing found |
| Absolute paths of a computer (paths starting at the root under Volumes, Users or home) | Nothing found |
| Email addresses other than noreply | Nothing found |
| Private key material (PEM private key headers) | Nothing found |
| Sync keys (seven groups of four Crockford characters) other than the allowed examples | Nothing found |
| LAN addresses (192.168.x.x and four-part 10.x.x.x) | Nothing found |
| Key and signing files (.jks, .keystore, .p12, .mobileprovision, .pem, key.properties) | Nothing found |
| History: paths and key material in every blob | Nothing found |
| Image metadata: an EXIF block, or a path, email or LAN address in any PNG chunk but the pixels (PNG pixel data is compressed, so the text checks above skip PNG files) | Nothing found (added 2 December 2026; the store screenshots were stripped of EXIF) |

Wi-Fi network names have no pattern that can be searched for; they are covered by looking at
every image (below) and by the rule that real data never enters the repository.

The script was shown to fail: an untracked file holding an invented absolute path and an invented
address made it report both and exit 1; the file was then deleted.

## Allow-list

| What | Why |
|---|---|
| `tool/audit_repo.sh` | It spells out the patterns it searches for. |
| `docs/release-audit.md` | This report names the checks. |
| The sync key `7K3M-9QXT-2B4D-HN6W-RJ8P-5VCA-0EZY` | The example in docs/01-product-plan.md; never used as a key. |
| Four test vectors in test/sync/sync_key_test.dart | Fixed values for tests, not anyone's key. |

## Images looked at

Branding artwork (`branding/`) and launcher icons (Android `mipmap-*`, iOS and macOS
`AppIcon.appiconset`) are left out by rule. Every other image:

| Image | Looked at |
|---|---|
| ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage.png | Checked: a 1 × 1 transparent pixel (Flutter's template) |
| ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage@2x.png | Checked: a 1 × 1 transparent pixel |
| ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage@3x.png | Checked: a 1 × 1 transparent pixel |
| docs/store/screenshots/ (55 images) | Checked one by one: demo data only; listed in docs/store/screenshots/CHECKED.md |

The store screenshots (coinbree-3g7.8, 2 December 2026) are in the table above; the script is
run again before publishing.
