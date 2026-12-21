#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="DLPWatch.app"
cache="${DLPWATCH_BUILD_CACHE:-$(mktemp -d "${TMPDIR:-/tmp}/dlpwatch.XXXXXXXX")}"
mkdir -p "$cache/Modules"
opts=(-swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path "$cache/Modules")
xcrun swiftc "${opts[@]}" Sources/Monitor.swift Tests/main.swift -o "$cache/tests"
"$cache/tests"
mkdir -p "$app/Contents/MacOS"
plutil -lint Info.plist
cp Info.plist "$app/Contents/"
xcrun swiftc "${opts[@]}" -O Sources/Monitor.swift Sources/main.swift -o "$app/Contents/MacOS/DLPWatch" -lsqlite3
codesign --force --sign - --timestamp=none "$app"
echo "Built $app"
