#!/bin/sh
# Add the macOS build this Mac runs to data/, check it against Apple's own tools, and show what changed.
set -e
cd "$(dirname "$0")/.."
build="$(sw_vers -buildVersion)"
swift build -c release --product daemondex
bin="$(swift build -c release --show-bin-path)/daemondex"
new="$(mktemp -t daemondex)"
trap 'rm -f "$new"' EXIT
"$bin" extract > "$new"
before="$(python3 -c 'import sys; sys.path.insert(0, "scripts"); from common import datasets; print(next((d["macOS"]["build"] for d in reversed(datasets()) if d["macOS"]["build"] != sys.argv[1]), ""))' "$build")"
cp "$new" "data/$build.json"
python3 scripts/check_data.py
python3 scripts/crosscheck.py
if [ -n "$before" ]; then "$bin" diff "data/$before.json" "data/$build.json"; else echo "data/$build.json is the only build so far, so there is nothing to compare it with."; fi
