#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

app="${DLPWATCH_BUILD_DIR:-.}/DLPWatch.app"
work=$(mktemp -d "${TMPDIR:-/tmp}/dlpwatch-build.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
modules="${DLPWATCH_BUILD_CACHE:-$work}/Modules"
mkdir -p "$modules"
# Swift records absolute module paths, so normalize reused caches.
modules=$(cd "$modules" && pwd -P)
plutil -lint Info.plist Resources/PrivacyInfo.xcprivacy
[[ -s Resources/AppIcon.icns ]] || { echo "Missing app icon" >&2; exit 1; }
minimum=$(plutil -extract LSMinimumSystemVersion raw Info.plist)
opts=(-swift-version 5 -module-cache-path "$modules")

# Run the synthetic suite natively, even when building the other CPU slice.
core=(Sources/Monitor.swift Sources/Preferences.swift Sources/WatchModel.swift)
xcrun swiftc "${opts[@]}" -target "$(uname -m)-apple-macosx$minimum" \
    "${core[@]}" Tests/*.swift -o "$work/tests" -lsqlite3
"$work/tests"

for arch in arm64 x86_64; do
    xcrun swiftc "${opts[@]}" -target "$arch-apple-macosx$minimum" -O \
        -module-name DLPWatch Sources/*.swift -o "$work/$arch" -lsqlite3
done

binary="$app/Contents/MacOS/DLPWatch"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp -X Info.plist "$app/Contents/"
cp -X Resources/AppIcon.icns Resources/PrivacyInfo.xcprivacy "$app/Contents/Resources/"
cp -X LICENSE "$app/Contents/Resources/LICENSE.txt"
xcrun lipo -create "$work/arm64" "$work/x86_64" -output "$binary"
for arch in arm64 x86_64; do xcrun lipo "$binary" -verify_arch "$arch"; done
codesign --force --sign - --timestamp=none --options runtime "$app"
codesign --verify --strict --all-architectures "$app"
echo "Built $app (Apple silicon and Intel)"
