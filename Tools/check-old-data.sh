#!/bin/zsh
# Checks that the checked-out code still opens older data, on the Mac, without a simulator or iPhone. Run it before merging
# a change to a saved model. It restores every backup in Ω Extra/Old Backups into a throwaway database, and opens a copy
# of the newest file in Ω Extra/Real Copies. The files themselves are only read.
# After merging a model change, add a backup made by the new version to Ω Extra/Old Backups.
# It can't check iCloud's own rules for models: try the change in Macro Dev too.
# Usage: Tools/check-old-data.sh [backup.macrobackup or copy.store ...]
set -euo pipefail
start_dir=$PWD
cd "$(dirname "$0")/.."

fail() {
    echo "$1" >&2
    exit 1
}

bundle_id=com.shreygangwar.Macro.Check
build_dir=~/Library/Developer/Xcode/DerivedData/Macro-Check
app="$build_dir/Check.app"

files=()
for file in "$@"; do
    [[ "$file" == /* ]] || file="$start_dir/$file"
    [[ -f "$file" ]] || fail "No file at $file"
    files+=("$file")
done
if (( ! $# )); then
    files=("$PWD/Ω Extra/Old Backups"/*.macrobackup(N) "$PWD/Ω Extra/Real Copies"/*.store(Nom[1]))
    (( $#files )) || fail "No backups in Ω Extra/Old Backups and no copies in Ω Extra/Real Copies."
fi

work=$(mktemp -d)
trap 'rm -rf "$work"; defaults delete $bundle_id >/dev/null 2>&1 || true' EXIT

echo "Building Macro for the Mac…"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
models=$(sed -n '/Schema(\[/,/\])/p' Macro/MacroApp.swift | grep -oE '[A-Za-z]+\.self' | paste -sd, -) || true
[[ -n "$models" ]] || fail "Couldn't find the list of models in MacroApp.swift."
echo "import SwiftData
let appModels: [any PersistentModel.Type] = [$models]" >"$work/models.swift"

sdk=$(xcrun --sdk macosx --show-sdk-path)
ios=$(grep -oE 'IPHONEOS_DEPLOYMENT_TARGET = [0-9.]+' Macro.xcodeproj/project.pbxproj | awk '{ print $3 }' | sort -V | tail -1)
sources=(Macro/**/*.swift(.))
sources=(${sources:#Macro/MacroApp.swift})
xcrun swiftc -o "$app/Contents/MacOS/Check" -module-name Macro -Onone -D DEBUG -j "$(sysctl -n hw.perflevel0.physicalcpu)" \
    -target "arm64-apple-ios$ios-macabi" -sdk "$sdk" \
    -Fsystem "$sdk/System/iOSSupport/System/Library/Frameworks" -I "$sdk/System/iOSSupport/usr/lib/swift" \
    -swift-version 5 -default-isolation MainActor -enable-bare-slash-regex \
    -enable-upcoming-feature NonisolatedNonsendingByDefault -enable-upcoming-feature InferIsolatedConformances \
    -enable-upcoming-feature MemberImportVisibility -enable-upcoming-feature GlobalActorIsolatedTypesUsability \
    "${sources[@]}" Tools/check-old-data.swift "$work/models.swift" >"$build_dir/check-old-data.log" 2>&1 \
    || { grep -E '^[^ ].* error:' "$build_dir/check-old-data.log" | sort -u | head -20 >&2; fail "Build failed. Full log: $build_dir/check-old-data.log"; }

cat >"$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$bundle_id</string>
<key>CFBundleExecutable</key><string>Check</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>UIDeviceFamily</key><array><integer>2</integer></array>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app" 2>/dev/null

fields() {
    sqlite3 "$1" "select m.name || '.' || c.name from sqlite_master m, pragma_table_info(m.name) c where m.type = 'table' and m.name glob 'Z[A-Z]*' order by 1;"
}

check() {
    local file=$1 target=$1 result expected before after dropped
    if [[ "$file" == *.store ]]; then
        target="$work/copy.store"
        rm -f "$target"*(N)
        cp "$file" "$target"
    fi
    result=$(CFFIXED_USER_HOME="$work" TMPDIR="$work/" "$app/Contents/MacOS/Check" "$target" "$work" 2>/dev/null | grep -aE '^(OPENED|FAILED) ' | tail -1) || true
    [[ "$result" == OPENED* ]] || { echo "${${result#FAILED }:-Macro crashed opening it}"; return 1; }

    if [[ "$file" == *.store ]]; then
        expected=$(sqlite3 "file:$file?immutable=1" "select 'OPENED ' || (select count(*) from ZLOGGEDENTRY where ZPARENTENTRY is null) || ' ' || (select count(*) from ZFOODITEM) || ' ' || (select count(*) from ZENTRYPHOTO);")
        [[ "$result" == "$expected" ]] || { echo "expected \"${expected#OPENED }\" logs, foods, and photos, got \"${result#OPENED }\""; return 1; }
        before=$(fields "file:$file?immutable=1")
        after=$(fields "$target")
        dropped=$(LC_ALL=C comm -23 <(echo "$before") <(echo "$after"))
        [[ -n "$before" && -z "$dropped" ]] || { echo "this code drops ${dropped//$'\n'/, }"; return 1; }
    fi
    echo "${result#OPENED }" | awk '{ print $1 " logs, " $2 " foods, " $3 " photos" }'
}

failures=0
for file in "${files[@]}"; do
    if message=$(check "$file"); then
        echo "ok      ${file:t}: $message"
    else
        echo "FAILED  ${file:t}: $message"
        (( failures += 1 ))
    fi
done
(( ! failures )) || fail "$failures of $#files didn't open. Don't merge this."
echo "All $#files opened."
