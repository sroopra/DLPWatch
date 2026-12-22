#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

# A partial signing configuration must never silently ship an ad hoc build.
identity=${DLPWATCH_SIGN_IDENTITY:-}
profile=${DLPWATCH_NOTARY_PROFILE:-}
keychain=${DLPWATCH_KEYCHAIN_PATH:-}
if [[ -n "$identity$profile$keychain" ]]; then
    if [[ -z "$identity" || "$identity" == "-" || -z "$profile" ]]; then
        echo "Set both DLPWATCH_SIGN_IDENTITY and DLPWATCH_NOTARY_PROFILE." >&2
        exit 1
    fi
    sign=(--sign "$identity" --timestamp)
    notary=(--keychain-profile "$profile" --wait --timeout 30m --output-format plist)
    if [[ -n "$keychain" ]]; then
        sign+=(--keychain "$keychain")
        notary+=(--keychain "$keychain")
    fi
else
    echo "Building an ad hoc test image. This build is not notarized." >&2
fi

version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
[[ "$version" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || { echo "Invalid version" >&2; exit 1; }
filename="DLPWatch-$version.dmg"
work=$(mktemp -d "${TMPDIR:-/tmp}/dlpwatch-package.XXXXXXXX")
image="$work/$filename"
stage="$work/volume"
mounted="$work/mounted"
cleanup() {
    if [[ -d "$mounted" ]]; then hdiutil detach "$mounted" || return 1; fi
    rm -rf "$work"
}
trap cleanup EXIT

# Only the freshly built bundle and the Applications shortcut enter the image.
DLPWATCH_BUILD_DIR="$stage" ./build.sh
app="$stage/DLPWatch.app"
ln -s /Applications "$stage/Applications"
if [[ -n "$identity" ]]; then
    codesign --force "${sign[@]}" --options runtime "$app"
    # Apple TN3127 identifies the Developer ID Application certificate extension.
    codesign --verify --strict --all-architectures \
        -R='anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists' "$app"
fi
hdiutil create -volname "Install DLP Watch" -fs HFS+ -format UDZO -srcfolder "$stage" "$image"

if [[ -n "$identity" ]]; then
    bundle=$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")
    codesign "${sign[@]}" --identifier "$bundle.dmg" "$image"
    result="$work/submission.plist"
    if ! xcrun notarytool submit "$image" "${notary[@]}" > "$result" ||
            [[ "$(plutil -extract status raw "$result")" != "Accepted" ]]; then
        echo "Notarization failed. Inspect the submission using xcrun notarytool log." >&2
        if [[ -s "$result" ]]; then plutil -extract id raw "$result" >&2 || true; fi
        exit 1
    fi
    xcrun stapler staple "$image"
    xcrun stapler validate "$image"
    codesign --verify --strict "$image"
fi

# Verify the downloadable product, without launching it or touching a live store.
hdiutil attach -readonly -nobrowse -noautoopen -verify -mountpoint "$mounted" "$image"
[[ "$(readlink "$mounted/Applications")" == /Applications ]]
app="$mounted/DLPWatch.app"
codesign --verify --strict --all-architectures "$app"
for arch in arm64 x86_64; do
    xcrun lipo "$app/Contents/MacOS/DLPWatch" -verify_arch "$arch"
done
cmp Info.plist "$app/Contents/Info.plist"
cmp LICENSE "$app/Contents/Resources/LICENSE.txt"
cmp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cmp Resources/PrivacyInfo.xcprivacy "$app/Contents/Resources/PrivacyInfo.xcprivacy"
hdiutil detach "$mounted"
mounted=""

mkdir -p dist
(cd "$work" && shasum -a 256 "$filename" > "$filename.sha256")
mv -f "$image" "$image.sha256" dist/
echo "Verified dist/$filename and generated dist/$filename.sha256"
