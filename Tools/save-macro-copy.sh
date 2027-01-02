#!/bin/zsh
# Saves a copy of the real Macro's data from a connected iPhone to Ω Extra/Real Copies/, which git ignores.
# Each copy is one .store file. Photo files never change, so all copies share the Photos folder.
# To get data back, turn a copy into a backup file with Tools/copy-to-backup.sh and restore that in Macro.
# Don't put a .store file back on the phone: iCloud would repeat every deletion made since.
# Usage: Tools/save-macro-copy.sh [device-udid]
set -euo pipefail
cd "$(dirname "$0")/.."

bundle_id=com.shreygangwar.Macro
copies="Ω Extra/Real Copies"
installs="Ω Extra/Real Installs.txt"
support="Library/Application Support"

fail() {
    echo "$1" >&2
    exit 1
}

device=${1:-$(xcrun devicectl list devices 2>/dev/null \
    | awk '/iPhone/ && /physical/ && (/available/ || /connected/) { for (i = 1; i <= NF; i++) if ($i ~ /^[0-9A-F]{8}-[0-9A-F]{16}$/) { print $i; exit } }')}
[[ -n "$device" ]] || fail "No connected iPhone found. Pass its UDID: $0 <udid>"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

xcrun devicectl device info apps --device "$device" --bundle-id $bundle_id --json-output "$work/apps.json" >/dev/null 2>&1 \
    || fail "Couldn't check the iPhone. Unlock it and try again."
installed=$(python3 -I -c '
import json, sys
apps = json.load(open(sys.argv[1]))["result"]["apps"]
print(any(app.get("bundleIdentifier") == sys.argv[2] for app in apps))' "$work/apps.json" $bundle_id) \
    || fail "Couldn't check the iPhone. Unlock it and try again."
if [[ "$installed" != True ]]; then
    echo "Macro isn't on this iPhone yet, so there's nothing to copy."
    exit 0
fi

fetch() {
    xcrun devicectl device copy from --device "$device" --domain-type appDataContainer --domain-identifier $bundle_id \
        --source "$support/$1" --destination "$work/$1" >/dev/null 2>&1
}

database_state() {
    xcrun devicectl device info files --device "$device" --domain-type appDataContainer --domain-identifier $bundle_id \
        --subdirectory "$support" --no-recurse --json-output "$work/files.json" >/dev/null 2>&1 || return 1
    python3 -I -c '
import json, sys
def files(o):
    if isinstance(o, dict):
        if o.get("name") in ("default.store", "default.store-wal"): yield o["name"], o["metadata"]["size"], o["metadata"]["lastModDate"]
        for v in o.values(): yield from files(v)
    elif isinstance(o, list):
        for v in o: yield from files(v)
print(sorted(set(files(json.load(open(sys.argv[1]))))))' "$work/files.json"
}

echo "Copying Macro's data…"
copied=false
for attempt in 1 2 3; do
    before=$(database_state) || fail "Couldn't read Macro's data. Unlock the iPhone and try again."
    [[ "$before" == *"'default.store'"* ]] || fail "Macro has no database on this iPhone. Open it once and try again."
    rm -f "$work/default.store" "$work/default.store-wal"
    fetch default.store || fail "Couldn't copy the database."
    [[ "$before" != *default.store-wal* ]] || fetch default.store-wal || fail "Couldn't copy the database."
    if [[ "$(database_state)" == "$before" ]]; then
        copied=true
        break
    fi
done
$copied || fail "Macro kept changing its data. Close it on the iPhone and try again."

query() { sqlite3 "$1" "$2"; }
query "$work/default.store" "pragma wal_checkpoint(truncate);" >/dev/null
[[ "$(query "$work/default.store" "pragma integrity_check;")" == ok ]] || fail "The copied database is damaged."

photos="$copies/Photos"
mkdir -p "$photos" "$work/photos"
needed=$(query "$work/default.store" "select cast(substr(ZIMAGEDATA, 2, 36) as text) from ZENTRYPHOTO where hex(substr(ZIMAGEDATA, 1, 1)) = '02';")
if [[ -n "$needed" ]]; then
    xcrun devicectl device copy from --device "$device" --domain-type appDataContainer --domain-identifier $bundle_id \
        --source "$support/.default_SUPPORT/_EXTERNAL_DATA" --destination "$work/photos" >/dev/null 2>&1 || fail "Couldn't copy the photos."
    [[ ! -d "$work/photos/_EXTERNAL_DATA" ]] || mv "$work"/photos/_EXTERNAL_DATA/*(N) "$work/photos/"
    rsync -a --ignore-existing --exclude _EXTERNAL_DATA "$work/photos/" "$photos/"
    for photo in ${(f)needed}; do
        [[ -s "$photos/$photo" ]] || fail "The copy is missing a photo ($photo). Close Macro on the iPhone and try again."
    done
fi

counts() {
    query "$1" "select (select count(*) from ZLOGGEDENTRY where ZPARENTENTRY is null) || ' logs, ' || (select count(*) from ZFOODITEM) || ' foods, ' || (select count(*) from ZENTRYPHOTO) || ' photos';"
}
last=("$copies"/*.store(Nom[1]))
now=$(counts "$work/default.store")
[[ -z "$last" ]] || earlier=$(counts "file:$last?immutable=1")

version=$(awk -F'  ' 'END { print $2 }' "$installs" 2>/dev/null) || version=
copy="$copies/$(date '+%Y-%m-%d %H%M%S') ${version:-unknown}.store"
mv "$work/default.store" "$copy"
echo "Saved $now: $copy"
[[ -z "${earlier:-}" ]] || echo "The last copy had $earlier."
