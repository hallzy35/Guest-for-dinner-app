#!/usr/bin/env bash
# Picks the newest Xcode on the runner (App Store uploads need a current SDK) and prints the simulators to use.
set -euo pipefail
xcode=$(ls -d /Applications/Xcode_*.app 2>/dev/null | grep -v -i beta | sort -V | tail -1 || true)
if [[ -n "$xcode" ]]; then sudo xcode-select -s "$xcode/Contents/Developer"; fi
xcodebuild -version

pick() { # newest available simulator whose name matches $1
  xcrun simctl list devices available -j | python3 -c '
import json, re, sys
pattern = re.compile(sys.argv[1])
best = None
for runtime, devices in json.load(sys.stdin)["devices"].items():
    if "iOS" not in runtime: continue
    version = tuple(int(x) for x in re.findall(r"\d+", runtime.split("iOS")[-1]))
    for d in devices:
        if pattern.search(d["name"]) and (best is None or version > best[0]):
            best = (version, d["udid"], d["name"])
print(best[1] if best else "")
' "$1"
}
iphone=$(pick '^iPhone \d+ Pro Max$'); [[ -n "$iphone" ]] || iphone=$(pick '^iPhone')
ipad=$(pick '^iPad Pro 13'); [[ -n "$ipad" ]] || ipad=$(pick '^iPad Pro'); [[ -n "$ipad" ]] || ipad=$(pick '^iPad')
echo "iPhone simulator: $iphone"; echo "iPad simulator: $ipad"
if [[ -n "${GITHUB_ENV:-}" ]]; then
  echo "IPHONE_SIM=$iphone" >> "$GITHUB_ENV"
  echo "IPAD_SIM=$ipad" >> "$GITHUB_ENV"
fi
