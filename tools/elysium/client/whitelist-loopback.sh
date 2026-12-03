#!/usr/bin/env bash
# Whitelist the loopback addresses RSProx binds for a proxy target.
#
# macOS allows only 127.0.0.1 on lo0 by default. RSProx identifies the world
# it is proxying by binding a distinct loopback address per world id:
#
#     127.<worldId >> 8>.<worldId & 0xFF>.<suffix>
#
# where <suffix> is 2 + the proxy target id (LocalAddressRanges.osrsSuffix).
# Target id 1 is therefore suffix 3.
#
# Usage:
#   whitelist-loopback.sh                 # add the aliases
#   whitelist-loopback.sh remove          # remove them again
#   MIN_WORLD_ID=300 MAX_WORLD_ID=650 GROUP_ID=3 whitelist-loopback.sh
set -euo pipefail

MIN_WORLD_ID=${MIN_WORLD_ID:-300}
MAX_WORLD_ID=${MAX_WORLD_ID:-650}
GROUP_ID=${GROUP_ID:-3}
MODE=${1:-add}

if ! command -v ifconfig >/dev/null 2>&1; then
    echo "ifconfig not found - this script is macOS only." >&2
    exit 1
fi

added=0
for ((w = MIN_WORLD_ID; w <= MAX_WORLD_ID; w++)); do
    ip="127.$((w / 256)).$((w % 256)).${GROUP_ID}"
    if [[ "${MODE}" == "remove" ]]; then
        sudo ifconfig lo0 -alias "${ip}" 2>/dev/null || true
    else
        sudo ifconfig lo0 alias "${ip}"
    fi
    added=$((added + 1))
done

if [[ "${MODE}" == "remove" ]]; then
    echo "Removed ${added} loopback aliases for worlds ${MIN_WORLD_ID}..${MAX_WORLD_ID} (group ${GROUP_ID})."
else
    echo "Added ${added} loopback aliases for worlds ${MIN_WORLD_ID}..${MAX_WORLD_ID} (group ${GROUP_ID})."
    echo "Verify with: ifconfig lo0 | grep ${GROUP_ID}"
fi
