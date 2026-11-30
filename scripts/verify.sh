#!/usr/bin/env bash
# Run on a Mac with Xcode 16+. Generates the project, builds, runs unit + UI tests on a simulator.
# Logs go to build/verify/. Paste build/verify/summary.txt and errors.txt back to continue stabilization.
set -uo pipefail
cd "$(dirname "$0")/.."
OUT=build/verify; mkdir -p "$OUT"; rm -rf "$OUT"/*.xcresult
command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate 2>&1 | tee "$OUT/xcodegen.log"; [ "${PIPESTATUS[0]}" -eq 0 ] || exit 10

# Prefer iPhone 15, else first available iPhone simulator.
DEST_NAME=$(xcrun simctl list devices available | grep -oE 'iPhone 15( Pro)?( Max)? \(' | head -1 | sed 's/ ($//')
[ -z "$DEST_NAME" ] && DEST_NAME=$(xcrun simctl list devices available | grep -oE 'iPhone [0-9]+[A-Za-z ]* \(' | head -1 | sed 's/ ($//')
echo "Simulator: $DEST_NAME" | tee "$OUT/simulator.txt"
COMMON=(-project Montra.xcodeproj -scheme Montra -destination "platform=iOS Simulator,name=$DEST_NAME" CODE_SIGNING_ALLOWED=NO)

xcodebuild build "${COMMON[@]}" > "$OUT/build.log" 2>&1; BUILD=$?
echo "BUILD_EXIT=$BUILD" | tee "$OUT/summary.txt"
grep -E "warning:" "$OUT/build.log" | sort -u > "$OUT/warnings.txt"
if [ "$BUILD" -ne 0 ]; then grep -E "error:" "$OUT/build.log" | sort -u | tee "$OUT/errors.txt"; exit 20; fi

xcodebuild test "${COMMON[@]}" -only-testing:MontraTests -enableCodeCoverage YES \
  -resultBundlePath "$OUT/unit.xcresult" > "$OUT/unit.log" 2>&1
echo "UNIT_EXIT=$?" | tee -a "$OUT/summary.txt"
xcodebuild test "${COMMON[@]}" -only-testing:MontraUITests \
  -resultBundlePath "$OUT/ui.xcresult" > "$OUT/ui.log" 2>&1
echo "UI_EXIT=$?" | tee -a "$OUT/summary.txt"
grep -E "Test Case .* (passed|failed)" "$OUT/unit.log" "$OUT/ui.log" > "$OUT/cases.txt" || true
grep -cE "passed" "$OUT/cases.txt" | sed 's/^/PASSED_CASES=/' | tee -a "$OUT/summary.txt"
grep -cE "failed" "$OUT/cases.txt" | sed 's/^/FAILED_CASES=/' | tee -a "$OUT/summary.txt"
