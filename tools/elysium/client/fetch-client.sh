#!/usr/bin/env bash
# Fetch a RuneLite client build and patch its login RSA modulus to Elysium's.
#
# RuneLite publishes two maven artifacts per build on https://repo.runelite.net:
#
#   net.runelite:client:<version>            RuneLite's own client classes
#   net.runelite:injected-client:<version>   the obfuscated OSRS game classes
#
# The login RSA lives in the injected client, so that is the jar that gets patched.
# RuneLite 1.13.6 is the build that ships OSRS revision 242.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
REPO="https://repo.runelite.net/net/runelite"

VERSION="1.13.6"
OUT="${HOME}/.runelite/elysium"
CACHE="${HOME}/.runelite/repository2"
SKIP_PATCH=0
SKIP_CACHE=0

usage() {
    cat <<EOF
Usage: $(basename "$0") [options]

  --version <v>   RuneLite version to fetch (default: ${VERSION})
  --out <dir>     where the Elysium client runtime is written (default: ${OUT})
  --cache <dir>   RuneLite cache to drop pristine copies into (default: ${CACHE})
  --no-patch      fetch only, do not patch the RSA modulus
  --no-cache      do not write pristine copies into the RuneLite cache
  -h, --help      show this help
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --version) VERSION="$2"; shift 2 ;;
        --out) OUT="$2"; shift 2 ;;
        --cache) CACHE="$2"; shift 2 ;;
        --no-patch) SKIP_PATCH=1; shift ;;
        --no-cache) SKIP_CACHE=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "unknown option: $1" >&2; usage >&2; exit 1 ;;
    esac
done

fetch() {
    local artifact="$1" version="$2" classifier="${3:-}"
    local name="${artifact}-${version}"
    if [[ -n "${classifier}" ]]; then
        name="${name}-${classifier}"
    fi
    local url="${REPO}/${artifact}/${version}/${name}.jar"
    local dest="${OUT}/${name}.jar"

    echo "Fetching ${url}"
    curl -fsSL -o "${dest}" "${url}"
    unzip -tq "${dest}" > /dev/null
    echo "  -> ${dest} ($(wc -c < "${dest}" | tr -d ' ') bytes)"

    if [[ "${SKIP_CACHE}" -eq 0 && -n "${CACHE}" ]]; then
        mkdir -p "${CACHE}"
        cp "${dest}" "${CACHE}/${name}.jar"
    fi
}

mkdir -p "${OUT}"

fetch client "${VERSION}"
fetch injected-client "${VERSION}"
# The full API jar, not the "runtime" classifier: the runtime one strips the
# net.runelite.api.gameval package, and RuneLite's built-in developer tools
# (enabled by --developer-mode) fail to start without it.
fetch runelite-api "${VERSION}"

if [[ "${SKIP_PATCH}" -eq 1 ]]; then
    echo "Skipping RSA patch."
    exit 0
fi

MODULUS="$(sed -n 's/^Modulus: //p' "${ROOT}/.data/client.key")"
if [[ -z "${MODULUS}" ]]; then
    echo "No modulus found in ${ROOT}/.data/client.key - run ./gradlew install first." >&2
    exit 1
fi

python3 "${ROOT}/tools/elysium/client/patch_client_rsa.py" \
    "${OUT}/injected-client-${VERSION}.jar" \
    "${MODULUS}" \
    -o "${OUT}/injected-client-${VERSION}-elysium.jar"

echo
echo "Patched client is ${OUT}/injected-client-${VERSION}-elysium.jar"
