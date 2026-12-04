#!/usr/bin/env bash
# Take a daily dump of the game database.
#
# Installed on the host as /usr/local/bin/elysium-backup.sh and run from
# /etc/cron.d/elysium-backup. The database credentials come from
# /etc/elysium/db.env, which the script reads and never prints.
#
# pg_dump creates its output file before it starts writing, so a failed dump
# leaves a zero byte file behind that looks like a valid backup. The dump
# therefore goes to a temporary path and is only moved into place once pg_dump
# has finished.
set -euo pipefail
DEST=/var/backups/elysium
mkdir -p "$DEST"
umask 077
set -a
. /etc/elysium/db.env
set +a
LIBPQ_URL="postgresql://${ELYSIUM_DB_USER}@${ELYSIUM_DB_URL#jdbc:postgresql://}"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
TMP="$DEST/.elysium_game-$STAMP.dump.part"
OUT="$DEST/elysium_game-$STAMP.dump"

trap 'rm -f "$TMP"' EXIT

PGPASSWORD="$ELYSIUM_DB_PASSWORD" pg_dump --dbname="$LIBPQ_URL" --format=custom --file="$TMP"

if [ ! -s "$TMP" ]; then
  echo "pg_dump produced an empty dump" >&2
  exit 1
fi

mv "$TMP" "$OUT"
echo "wrote $OUT ($(stat -c%s "$OUT") bytes)"
find "$DEST" -name "elysium_game-*.dump" -mtime +14 -delete
