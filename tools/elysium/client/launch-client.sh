#!/usr/bin/env bash
# Launch a patched RuneLite client against the local Elysium server.
#
# Three things make this work, and all three are non-obvious:
#
# 1. RuneLite refuses a jav_config whose host is not a Jagex one - the released
#    1.13.6 ClientLoader throws "invalid jav_config host: <host>" unless the host
#    ends with ".jagex.com" or ".runescape.com". The JDK's own hosts file is used
#    to alias such a name to loopback, so no root and no /etc/hosts edit is needed.
#
# 2. The client takes the game host from the jav_config's `codebase` and always
#    dials port 43594, which is hardcoded in the client. Elysium's codebase is
#    http://127.0.0.1:8080/, so the game socket lands on 127.0.0.1:43594.
#
# 3. The JS5 gamepack is NOT fetched from the codebase: RuneLite pulls it from
#    its own CDN (static.runelite.net), so the server does not have to serve it.
#
# The macOS full-screen adapter needs the java.desktop exports, otherwise the
# client dies with an IllegalAccessError before the window appears.
#
# Developer mode needs -ea: RuneLite's main() checks for assertions and, when
# they are off, pops a "Developers should enable assertions" fatal error and
# returns before the client starts.
#
# The full runelite-api jar is on the classpath rather than the "runtime"
# classifier: developer mode switches on RuneLite's built-in developer tools,
# which read net.runelite.api.gameval classes that the runtime jar strips.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
RUNELITE="${RUNELITE_HOME:-$HOME/.runelite}"
VERSION="${RUNELITE_VERSION:-1.13.6}"
CENTRAL_PORT="${CENTRAL_PORT:-8080}"
ALIAS="${CLIENT_HOST_ALIAS:-oldschool209.runescape.com}"
PROFILE="${CLIENT_PROFILE:-elysium}"

if [[ -z "${JAVA_HOME:-}" ]]; then
    JAVA_HOME="$(/usr/libexec/java_home -v 21)"
fi

CLIENT_JAR="${RUNELITE}/elysium/client-${VERSION}.jar"
INJECTED_JAR="${RUNELITE}/elysium/injected-client-${VERSION}-elysium.jar"
API_JAR="${RUNELITE}/elysium/runelite-api-${VERSION}.jar"

for jar in "${CLIENT_JAR}" "${INJECTED_JAR}" "${API_JAR}"; do
    if [[ ! -f "${jar}" ]]; then
        echo "Missing ${jar} - run tools/elysium/client/fetch-client.sh first." >&2
        exit 1
    fi
done

# The JDK hosts file replaces /etc/hosts, so the RuneLite API hosts have to be
# resolved and pinned too, otherwise the client cannot reach them.
HOSTS_FILE="${RUNELITE}/elysium/hosts"
mkdir -p "$(dirname "${HOSTS_FILE}")"
{
    echo "127.0.0.1 ${ALIAS}"
    for host in api.runelite.net static.runelite.net; do
        ip="$(dig +short "${host}" @1.1.1.1 2>/dev/null | tail -1)"
        if [[ -n "${ip}" ]]; then
            echo "${ip} ${host}"
        fi
    done
} > "${HOSTS_FILE}"

CLASSPATH="${CLIENT_JAR}:${INJECTED_JAR}:${API_JAR}"
for jar in "${RUNELITE}"/repository2/*.jar; do
    case "${jar}" in
        *client-*.jar|*injected-client-*.jar|*runelite-api-*.jar) continue ;;
    esac
    CLASSPATH="${CLASSPATH}:${jar}"
done

exec "${JAVA_HOME}/bin/java" \
    -ea \
    --add-exports java.desktop/com.apple.eawt=ALL-UNNAMED \
    --add-exports java.desktop/com.apple.eawt.event=ALL-UNNAMED \
    -Djdk.net.hosts.file="${HOSTS_FILE}" \
    -cp "${CLASSPATH}" net.runelite.client.RuneLite \
    --jav_config "http://${ALIAS}:${CENTRAL_PORT}/jav_config.ws" \
    --developer-mode \
    --noupdate \
    --profile "${PROFILE}" \
    "$@"
