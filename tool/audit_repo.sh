#!/usr/bin/env bash
# Release audit: no personal data, no local paths, no keys in the repository.
# Run from the repository root. Scans every tracked file and every untracked
# file that is not ignored (what a commit could pick up), binary included, and
# every blob in history for paths and key material. Exits 1 on any finding.
set -uo pipefail

# Files where a match is expected, with the reason.
allow=(
  # This script spells out the patterns it searches for.
  'tool/audit_repo.sh'
  # The audit report names the checks and the generic example paths.
  'docs/release-audit.md'
)

# Sync keys that are not anyone's: the product plan's example and the test
# vectors (all zeros, all Z's, a repeating pattern, a fixed generated one).
example_keys=(
  '7K3M-9QXT-2B4D-HN6W-RJ8P-5VCA-0EZY'
  '0000-0000-0000-0000-0000-0000-0000'
  '000G-40R4-0M30-E209-185G-R38E-1W73'
  'ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZWJH'
  'MNDA-APN5-BAJN-N9AT-MNDA-APN5-B8YS'
)

found=0

files() {
  git ls-files -z --cached --others --exclude-standard |
    while IFS= read -r -d '' f; do
      [[ -f "$f" ]] || continue
      local skip=0
      for a in "${allow[@]}"; do [[ "$f" == "$a" ]] && skip=1; done
      ((skip)) || printf '%s\0' "$f"
    done
}

# The same list without PNG images: their pixel data is compressed noise that
# text patterns match by chance. Their metadata is checked on its own below,
# and every picture is looked at by eye (docs/store/screenshots/CHECKED.md).
text_files() {
  files | tr '\0' '\n' | grep -v '\.png$' | tr '\n' '\0'
}

check() {
  local title="$1" pattern="$2"
  echo "== $title"
  local hits
  hits=$(text_files | xargs -0 grep -lE -- "$pattern" 2>/dev/null)
  if [[ -n "$hits" ]]; then
    echo "$hits" | sed 's/^/  found: /'
    found=1
  else
    echo "  nothing found"
  fi
}

echo "== Real data under data/"
if [[ -n "$(git ls-files data)" ]]; then
  git ls-files data | sed 's/^/  found: /'
  found=1
else
  echo "  nothing found"
fi

# A path that starts at the root; a relative import such as ../home/ is not one.
check "Absolute paths of a computer" '(^|[^A-Za-z0-9._/-])/(Volumes|Users|home)/[A-Za-z0-9._-]+'
echo "== Email addresses (other than noreply)"
emails=$(text_files | xargs -0 grep -oHaE '[A-Za-z0-9._%+-]+@([A-Za-z0-9-]+\.)+[A-Za-z]{2,24}\b' 2>/dev/null |
  grep -viE ':noreply@|:[^:]*@[0-9]+x\.')
if [[ -n "$emails" ]]; then
  echo "$emails" | sed 's/^/  found: /'
  found=1
else
  echo "  nothing found"
fi
check "Private key material" \
  'BEGIN (RSA |EC |OPENSSH |DSA )?PRIVATE KEY'
echo "== Sync keys (seven groups of four Crockford characters)"
keys=$(text_files | xargs -0 grep -ohE '\b[0-9A-HJKMNP-TV-Z]{4}(-[0-9A-HJKMNP-TV-Z]{4}){6}\b' 2>/dev/null |
  sort -u | grep -vxF -f <(printf '%s\n' "${example_keys[@]}"))
if [[ -n "$keys" ]]; then
  echo "$keys" | sed 's/^/  found: /'
  found=1
else
  echo "  nothing found (examples and test vectors allowed)"
fi
check "LAN addresses" \
  '\b(192\.168\.[0-9]{1,3}\.[0-9]{1,3}|10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3})\b'

echo "== Image metadata (every PNG chunk but the pixels)"
meta=$(files | tr '\0' '\n' | grep '\.png$' | python3 -c '
import re, struct, sys
pat = re.compile(rb"/(Volumes|Users|home)/|@[A-Za-z0-9-]+\.[A-Za-z]{2,}|192\.168\.")
for f in sys.stdin.read().split():
    d = open(f, "rb").read()
    i = 8
    while i + 8 <= len(d):
        n = struct.unpack(">I", d[i:i + 4])[0]
        kind, body = d[i + 4:i + 8], d[i + 8:i + 8 + n]
        # EXIF can carry a location: never wanted. Other text (an image
        # editor dates) only when it names a path, an address or a LAN.
        if kind != b"IDAT" and (kind == b"eXIf" or pat.search(body)):
            print(f + ": " + kind.decode("latin-1"))
        i += 12 + n
')
if [[ -n "$meta" ]]; then
  echo "$meta" | sed 's/^/  found: /'
  found=1
else
  echo "  nothing found"
fi

echo "== Key and signing files"
signing=$(files | tr '\0' '\n' |
  grep -E '\.(jks|keystore|p12|mobileprovision|pem)$|(^|/)key\.properties$')
if [[ -n "$signing" ]]; then
  echo "$signing" | sed 's/^/  found: /'
  found=1
else
  echo "  nothing found"
fi

echo "== History: every blob"
history=$(git cat-file --batch-all-objects --batch-check='%(objectname) %(objecttype)' |
  awk '$2 == "blob" { print $1 }' |
  git cat-file --batch |
  grep -acE '/(Volumes|Users)/[A-Za-z0-9._-]+|BEGIN (RSA |EC |OPENSSH |DSA )?PRIVATE KEY')
if [[ "${history:-0}" -gt 0 ]]; then
  echo "  found: $history matching lines in history (report to the owner; not rewritten here)"
  found=1
else
  echo "  nothing found"
fi

exit "$found"
