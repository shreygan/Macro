#!/bin/zsh
# Copies saved AI eval runs from a connected iPhone into Ω Extra/Eval Runs/, which git ignores.
# Usage: Tools/Evals/pull-eval-runs.sh [device-udid]
set -euo pipefail
cd "$(dirname "$0")/../.."
runs="Ω Extra/Eval Runs"

device=${1:-$(xcrun devicectl list devices 2>/dev/null \
    | awk '/physical/ && (/available/ || /connected/) { for (i = 1; i <= NF; i++) if ($i ~ /^[0-9A-F]{8}-[0-9A-F]{16}$/) { print $i; exit } }')}

if [[ -z "$device" ]]; then
    echo "No connected iPhone found. Pass its UDID: $0 <udid>" >&2
    exit 1
fi

mkdir -p "$runs"
xcrun devicectl device copy from \
    --device "$device" \
    --domain-type appDataContainer \
    --domain-identifier com.Shreyanka.Macro \
    --source Documents/EvalRuns \
    --destination "$runs" >/dev/null

ls -1t "$runs" | head -5
