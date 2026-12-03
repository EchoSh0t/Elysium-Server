#!/usr/bin/env bash
# Write the RSProx proxy target for the Elysium server.
#
# RSProx sits between the OSRS client and the server: it serves a rewritten
# jav_config.ws and patches the client's RSA modulus, so the client trusts
# Elysium's key. The modulus is the Modulus line of .data/client.key - the
# matching private key in .data/game.key never leaves the server.
#
# The target file is read by RSProx from ~/.rsprox/proxy-targets.yaml.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
TARGETS="${HOME}/.rsprox/proxy-targets.yaml"

MODULUS="$(sed -n 's/^Modulus: //p' "${ROOT}/.data/client.key")"
REVISION="$(sed -n 's/^revision: *//p' "${ROOT}/game.yml")"
PORT="$(sed -n 's/^game-port: *//p' "${ROOT}/game.yml")"

if [[ -z "${MODULUS}" ]]; then
    echo "No modulus found in ${ROOT}/.data/client.key - run ./gradlew install first." >&2
    exit 1
fi
if [[ -z "${REVISION}" ]]; then
    echo "No revision found in ${ROOT}/game.yml." >&2
    exit 1
fi
if [[ -z "${PORT}" ]]; then
    echo "No game-port found in ${ROOT}/game.yml." >&2
    exit 1
fi

mkdir -p "$(dirname "${TARGETS}")"

cat > "${TARGETS}" <<YAML
config:
  - id: 1
    name: Elysium
    jav_config_url: https://client.blurite.io/jav_local_${REVISION}.ws
    varp_count: 15000
    revision: ${REVISION}
    game_server_port: ${PORT}
    modulus: ${MODULUS}
YAML

echo "Wrote ${TARGETS} (revision ${REVISION}, game server port ${PORT})."
echo "Target id 1 maps to loopback suffix 3 - run tools/elysium/client/whitelist-loopback.sh before starting RSProx."
