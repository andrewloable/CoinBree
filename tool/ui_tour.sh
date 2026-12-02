#!/usr/bin/env bash
# Runs integration_test/ui_tour_test.dart on an iOS simulator and saves a
# screenshot of every screen it reaches, in light, dark and large text.
#
#   tool/ui_tour.sh <simulator name or UDID> <output folder>
#
# UI_TOUR_TEST picks another test (the store screenshots:
# integration_test/store_shots_test.dart) and UI_TOUR_ARGS adds flutter test
# arguments (--dart-define=COINBREE_DEMO=true for those).
#
# The simulator's CoinBree is uninstalled first; everything shown is invented
# demo data. Used for UI reviews (docs/ui-review.md) and store screenshots.
set -uo pipefail
SIM="${1:?simulator name or UDID}"
OUT="${2:?output folder}"
cd "$(dirname "$0")/.."
mkdir -p "$OUT"

xcrun simctl boot "$SIM" 2>/dev/null
xcrun simctl bootstatus "$SIM" -b >/dev/null 2>&1
xcrun simctl uninstall "$SIM" tech.loable.coinbree 2>/dev/null
xcrun simctl status_bar "$SIM" override --time 9:41 --batteryState charged \
  --batteryLevel 100 --wifiBars 3 --cellularBars 4 2>/dev/null
xcrun simctl ui "$SIM" appearance light 2>/dev/null
xcrun simctl ui "$SIM" content_size large 2>/dev/null

log="$OUT/run.log"
: > "$log"
# shellcheck disable=SC2086
flutter test "${UI_TOUR_TEST:-integration_test/ui_tour_test.dart}" \
  ${UI_TOUR_ARGS:-} -d "$SIM" > "$log" 2>&1 &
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
          xcrun simctl io "$SIM" screenshot "$OUT/$name.png" >/dev/null 2>&1
          echo "shot $name" ;;
        *"SIZE large"*) xcrun simctl ui "$SIM" content_size accessibility-medium ;;
        *"SIZE normal"*) xcrun simctl ui "$SIM" content_size large ;;
      esac
    done
    seen=$n
  fi
  sleep 0.3
done
wait "$test_pid"
status=$?
xcrun simctl ui "$SIM" content_size large 2>/dev/null
grep -E "MISS|TOUR DONE|SHOTS DONE|All tests passed|Some tests failed" "$log"
exit "$status"
