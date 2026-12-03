#!/usr/bin/env bash
# Publishes the server's RSA public modulus in the client jav_config.
#
# The launcher has to patch the game client's login key with the server's public
# modulus before it can log in. Baking the modulus into the launcher would mean a
# rebuild per server, because the server generates a new key pair on every fresh
# install, so the server publishes its own modulus in the jav_config it already
# serves and the launcher reads it from there.
#
# The modulus is the public half of the key pair and is safe to publish. The
# private key in .data/game.key never leaves the server.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
KEY_FILE="${REPO_ROOT}/.data/client.key"
CONFIG_FILE="${REPO_ROOT}/game.yml"

if [[ ! -f "${KEY_FILE}" ]]; then
    echo "error: ${KEY_FILE} not found." >&2
    echo "Run './gradlew install' to generate the server's RSA keys first." >&2
    exit 1
fi

MODULUS="$(sed -n 's/^Modulus: //p' "${KEY_FILE}")"
if [[ ${#MODULUS} -ne 256 ]] || [[ -n "$(printf '%s' "${MODULUS}" | tr -d '0-9a-f')" ]]; then
    echo "error: ${KEY_FILE} does not hold a 256 character hex modulus." >&2
    exit 1
fi

if [[ ! -f "${CONFIG_FILE}" ]]; then
    echo "error: ${CONFIG_FILE} not found." >&2
    echo "Run './gradlew install' to create the server configuration first." >&2
    exit 1
fi

if grep -q '"elysium_modulus"' "${CONFIG_FILE}"; then
    sed -i.bak "s|\"elysium_modulus\": \".*\"|\"elysium_modulus\": \"${MODULUS}\"|" "${CONFIG_FILE}"
else
    sed -i.bak "s|^\(      \"param=25\": \".*\"\)$|\1\n      \"elysium_modulus\": \"${MODULUS}\"|" "${CONFIG_FILE}"
fi
rm -f "${CONFIG_FILE}.bak"

if ! grep -q "\"elysium_modulus\": \"${MODULUS}\"" "${CONFIG_FILE}"; then
    echo "error: could not publish the modulus into ${CONFIG_FILE}." >&2
    exit 1
fi

echo "Published the client modulus in ${CONFIG_FILE}."
echo "Restart the server for it to take effect."
