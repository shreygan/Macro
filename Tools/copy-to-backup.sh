#!/bin/zsh
# Turns a copy from Tools/save-macro-copy.sh into a .macrobackup file, using a simulator with no Apple Account.
# To restore it: AirDrop it to the iPhone, save it to Files, then Macro › Settings › Import › Full Backup.
# The checked-out code has to be as new as the version that saved the copy, or newer: older code drops newer fields.
# Usage: Tools/copy-to-backup.sh "Ω Extra/Real Copies/<copy>.store" [output.macrobackup]
set -euo pipefail
start_dir=$PWD
cd "$(dirname "$0")/.."

fail() {
    echo "$1" >&2
    exit 1
}

[[ -n "${1:-}" ]] || fail "Say which copy: $0 \"Ω Extra/Real Copies/<copy>.store\""
absolute() { [[ "$1" == /* ]] && echo "$1" || echo "$start_dir/$1"; }
copy=$(absolute "$1")
[[ -f "$copy" ]] || fail "No copy at $copy"
output=$(absolute "${2:-${copy%.store}.macrobackup}")
[[ ! -e "$output" ]] || fail "$output already exists."
photos="$(dirname "$copy")/Photos"

# The real app's ID, as Macro refuses backups made by Macro Dev.
bundle_id=com.shreygangwar.Macro
simulator="Macro Copy"
build_dir=~/Library/Developer/Xcode/DerivedData/Macro-Copy
udid=$(xcrun simctl list devices available | awk -F'[()]' -v name="$simulator" '$1 ~ "^ *" name " $" { print $2; exit }')
[[ -n "$udid" ]] || udid=$(xcrun simctl create "$simulator" "iPhone 17")

mkdir -p "$build_dir"
echo "Building Macro for the simulator…"
xcodebuild build -project Macro.xcodeproj -scheme "Macro Debug" -configuration Debug \
    -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$build_dir" \
    APP_BUNDLE_ID=$bundle_id >"$build_dir/copy-to-backup.log" 2>&1 \
    || { grep -E 'error:' "$build_dir/copy-to-backup.log" | sort -u >&2; fail "Build failed. Full log: $build_dir/copy-to-backup.log"; }

work=$(mktemp -d)
trap 'rm -rf "$work"; xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true' EXIT
xcrun simctl bootstatus "$udid" -b >/dev/null
xcrun simctl uninstall "$udid" $bundle_id
xcrun simctl install "$udid" "$build_dir/Build/Products/Debug-iphonesimulator/Macro.app"
support="$(xcrun simctl get_app_container "$udid" $bundle_id data)/Library/Application Support"
mkdir -p "$support/.default_SUPPORT"
cp "$copy" "$support/default.store"
[[ ! -d "$photos" ]] || cp -cR "$photos" "$support/.default_SUPPORT/_EXTERNAL_DATA"

fields() {
    sqlite3 "$1" "select m.name || '.' || c.name from sqlite_master m, pragma_table_info(m.name) c where m.type = 'table' and m.name glob 'Z[A-Z]*' order by 1;"
}

echo "Exporting…"
backup="$work/copy.macrobackup"
result=$(SIMCTL_CHILD_EXPORT_COPY_TO="$backup" xcrun simctl launch --console-pty "$udid" $bundle_id 2>&1 | tr -d '\r' | grep -aoE '(EXPORTED|FAILED) .*' | head -1) || true
expected=$(sqlite3 "file:$copy?immutable=1" "select 'EXPORTED ' || (select count(*) from ZLOGGEDENTRY where ZPARENTENTRY is null) || ' ' || (select count(*) from ZFOODITEM) || ' ' || (select count(*) from ZENTRYPHOTO);")
[[ "$result" == "$expected" ]] || fail "The backup didn't match the copy, so it wasn't kept. Expected \"$expected\", got \"${result:-nothing}\"."
before=$(fields "file:$copy?immutable=1")
after=$(fields "$support/default.store")
dropped=$(LC_ALL=C comm -23 <(echo "$before") <(echo "$after"))
[[ -n "$before" && -z "$dropped" ]] || fail "This code dropped fields the copy has, so no backup was made. Check out code at least as new as the copy. Dropped: ${dropped//$'\n'/, }"
mv "$backup" "$output"
echo "Made $output"
