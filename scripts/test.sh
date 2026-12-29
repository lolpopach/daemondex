#!/bin/sh
# Every check. With only the Command Line Tools, Swift Testing needs its macro plugin named or `swift test` fails at random.
set -e
cd "$(dirname "$0")/.."
plugins="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
if [ -d "$plugins" ]; then swift test -Xswiftc -plugin-path -Xswiftc "$plugins"; else swift test; fi
python3 scripts/check_notes.py
python3 scripts/check_data.py
