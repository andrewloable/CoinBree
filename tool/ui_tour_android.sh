#!/usr/bin/env bash
# tool/ui_tour.sh for an Android emulator: the same tour (or UI_TOUR_TEST,
# with UI_TOUR_ARGS), screenshots with adb, the text size with font_scale,
# and a clean demo status bar.
#
#   tool/ui_tour_android.sh <emulator serial> <output folder>
#
# CoinBree blocks screen capture on Android; only a build run with
# --dart-define=COINBREE_DEMO=true lifts that, so pass it in UI_TOUR_ARGS for
# pictures. The emulator's CoinBree is uninstalled first.
set -uo pipefail
DEV="${1:?emulator serial}"
OUT="${2:?output folder}"
cd "$(dirname "$0")/.."
mkdir -p "$OUT"
a() { adb -s "$DEV" "$@"; }

a uninstall tech.loable.coinbree >/dev/null 2>&1
a shell settings put system font_scale 1.0
a shell settings put global sysui_demo_allowed 1
for c in "enter" "clock -e hhmm 0941" "battery -e level 100 -e plugged false" \
  "network -e wifi show -e level 4" "notifications -e visible false"; do
  # shellcheck disable=SC2086
  a shell am broadcast -a com.android.systemui.demo -e command $c >/dev/null
done

log="$OUT/run.log"
: > "$log"
# shellcheck disable=SC2086
flutter test "${UI_TOUR_TEST:-integration_test/ui_tour_test.dart}" \
  ${UI_TOUR_ARGS:-} -d "$DEV" > "$log" 2>&1 &
test_pid=$!
seen=0
while kill -0 "$test_pid" 2>/dev/null; do
  n=$(wc -l < "$log")
  if [ "$n" -gt "$seen" ]; then
    sed -n "$((seen + 1)),${n}p" "$log" | while IFS= read -r line; do
      case "$line" in
        *"SHOT "*)
          name=${line##*SHOT }; name=${name%%[[:space:]]*}
          sleep 0.6
          a exec-out screencap -p > "$OUT/$name.png"
          echo "shot $name" ;;
        *"SIZE large"*) a shell settings put system font_scale 1.6 ;;
        *"SIZE normal"*) a shell settings put system font_scale 1.0 ;;
      esac
    done
    seen=$n
  fi
  sleep 0.3
done
wait "$test_pid"
status=$?
a shell settings put system font_scale 1.0
a shell am broadcast -a com.android.systemui.demo -e command exit >/dev/null
grep -E "MISS|TOUR DONE|SHOTS DONE|All tests passed|Some tests failed" "$log"
exit "$status"
