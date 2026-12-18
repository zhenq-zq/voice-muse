#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
# Command Line Tools keep Swift Testing outside the default search paths.
CLT=/Library/Developer/CommandLineTools
FLAGS=()
if [ "$(xcode-select -p)" = "$CLT" ]; then
    F="$CLT/Library/Developer/Frameworks"
    FLAGS=(-Xswiftc -F -Xswiftc "$F"
           -Xswiftc -plugin-path -Xswiftc "$CLT/usr/lib/swift/host/plugins/testing"
           -Xlinker -F -Xlinker "$F" -Xlinker -rpath -Xlinker "$F"
           -Xlinker -rpath -Xlinker "$CLT/Library/Developer/usr/lib")
fi
swift test "${FLAGS[@]}" "$@"
