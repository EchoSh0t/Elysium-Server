#!/usr/bin/env bash
# Applies Elysium's realm configuration to the embedded PostgreSQL database.
#
# The realm row lives in the central database, which this server runs as an
# embedded PostgreSQL instance. That instance picks a random port on every
# boot and records it on line 4 of the PGDATA's postmaster.pid, so the port is
# discovered here rather than hardcoded. The server reads the realm
# configuration once at startup, so a restart is required after this runs.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PGDATA_DIR="${REPO_ROOT}/.data/postgres"
PID_FILE="${PGDATA_DIR}/postmaster.pid"

if [[ ! -f "${PID_FILE}" ]]; then
    echo "error: ${PID_FILE} not found." >&2
    echo "The embedded database only exists while the server is running." >&2
    echo "Start it once with './gradlew run', then re-run this script." >&2
    exit 1
fi

PORT="$(sed -n '4p' "${PID_FILE}")"
if [[ ! "${PORT}" =~ ^[0-9]+$ ]]; then
    echo "error: could not read the PostgreSQL port from ${PID_FILE}" >&2
    exit 1
fi

PSQL="$(command -v psql || true)"
if [[ -z "${PSQL}" ]]; then
    echo "error: psql not found on PATH." >&2
    echo "Install the PostgreSQL client, or export PATH=\"/opt/homebrew/opt/libpq/bin:\$PATH\"" >&2
    exit 1
fi

echo "Applying Elysium realm configuration to postgres@localhost:${PORT}/postgres"

PGPASSWORD=postgres "${PSQL}" \
    --host localhost \
    --port "${PORT}" \
    --username postgres \
    --dbname postgres \
    --set ON_ERROR_STOP=1 \
    --command "
UPDATE realms
SET name = 'Elysium',
    login_message = 'Welcome to Elysium.',
    player_xp_rate_in_hundreds = 100,
    global_xp_rate_in_hundreds = 100
WHERE realm_id = 255;
"

echo "Applied. Restart the server for the change to take effect."
