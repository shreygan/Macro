#!/bin/zsh
# Builds the real Macro from main and installs it on a connected iPhone, after saving a copy of its data.
# Everything run from Xcode is Macro Dev; only this script gives a build the real app's ID and iCloud container.
# Usage: Tools/install-macro.sh [--build-only] [device-udid]
#   --build-only  build and check the app on any branch, without installing it
set -euo pipefail
cd "$(dirname "$0")/.."

bundle_id=com.shreygangwar.Macro
container=iCloud.com.shreygangwar.Macro
build_dir=~/Library/Developer/Xcode/DerivedData/Macro-Real
installs="Ω Extra/Real Installs.txt"

build_only=false
if [[ "${1:-}" == "--build-only" ]]; then
    build_only=true
    shift
fi

fail() {
    echo "$1" >&2
    exit 1
}

check_tree() {
    [[ "$(git branch --show-current)" == main ]] || fail "Not on main. The real Macro is only built from main."
    [[ -z "$(git status --porcelain)" ]] || fail "There are uncommitted changes. Commit or remove them first."
    [[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || fail "main doesn't match origin/main. Pull or push first."
}

if ! $build_only; then
    git fetch --quiet origin main
    check_tree

    device=${1:-$(xcrun devicectl list devices 2>/dev/null \
        | awk '/iPhone/ && /physical/ && (/available/ || /connected/) { for (i = 1; i <= NF; i++) if ($i ~ /^[0-9A-F]{8}-[0-9A-F]{16}$/) { print $i; exit } }')}
    [[ -n "$device" ]] || fail "No connected iPhone found. Pass its UDID: $0 <udid>"
fi

commit=$(git rev-parse --short HEAD)
mkdir -p "$build_dir"
echo "Building Macro from ${commit}…"
xcodebuild build \
    -project Macro.xcodeproj -scheme Macro -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$build_dir" -allowProvisioningUpdates \
    APP_BUNDLE_ID=$bundle_id ICLOUD_CONTAINER=$container APP_DISPLAY_NAME=Macro APP_ICON_NAME=AppIcon \
    >"$build_dir/install-macro.log" 2>&1 \
    || { grep -E 'error:' "$build_dir/install-macro.log" | sort -u >&2; fail "Build failed. Full log: $build_dir/install-macro.log"; }

app="$build_dir/Build/Products/Release-iphoneos/Macro.app"
entitlements=$(mktemp)
trap 'rm -f "$entitlements"' EXIT
codesign -d --entitlements - --xml "$app" >"$entitlements" 2>/dev/null

[[ "$(plutil -extract CFBundleIdentifier raw -o - "$app/Info.plist")" == "$bundle_id" ]] \
    || fail "The built app doesn't have the real app's ID. Not installed."
[[ "$(plutil -extract ICloudContainer raw -o - "$app/Info.plist")" == "$container" ]] \
    || fail "The built app doesn't use the real iCloud container. Not installed."
[[ "$(/usr/libexec/PlistBuddy -c 'Print :com.apple.developer.icloud-container-identifiers' "$entitlements" | sed '1d;$d' | xargs)" == "$container" ]] \
    || fail "The built app isn't signed for the real iCloud container alone. Not installed."
[[ "$(/usr/libexec/PlistBuddy -c 'Print :com.apple.developer.private-cloud-compute' "$entitlements")" == true ]] \
    || fail "The built app isn't signed for Private Cloud Compute. Not installed."

if $build_only; then
    echo "Built and checked, not installed: $app"
    exit 0
fi

check_tree
[[ "$(git rev-parse --short HEAD)" == "$commit" ]] || fail "main moved while building. Run this again."

Tools/save-macro-copy.sh "$device" || fail "Couldn't save a copy of Macro's data first, so nothing was installed."

xcrun devicectl device install app --device "$device" "$app" >/dev/null
mkdir -p "$(dirname "$installs")"
echo "$(date '+%Y-%m-%d %H:%M %z')  $commit  $(git log -1 --format=%s)  $device" >>"$installs"
echo "Installed Macro $commit."
