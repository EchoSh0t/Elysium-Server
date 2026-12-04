#!/usr/bin/env bash
# Restore accounts and characters from a pg_dump of the game database.
#
# Usage: restore_accounts.sh <dump-file>
#
# Two things here are easy to get wrong:
#
#   1. Load order. account_characters.account_id is a foreign key into
#      accounts, so accounts has to be restored first.
#
#   2. Identity sequences. pg_dump stores explicit ids, and pg_restore writes
#      them back as-is without moving the sequence behind them. The sequence
#      stays at its old value, so the next INSERT picks an id that is already
#      taken and every new registration fails with a duplicate key on the
#      primary key. The sequences are reset to max(id) below.
set -euo pipefail

DUMP="${1:?usage: restore_accounts.sh <dump-file>}"
DB_ENV="${ELYSIUM_DB_ENV:-/etc/elysium/db.env}"
DB_NAME="${ELYSIUM_DB_NAME:-elysium_game}"

[ -f "$DUMP" ] || { echo "dump not found: $DUMP" >&2; exit 1; }
[ -f "$DB_ENV" ] || { echo "db env not found: $DB_ENV" >&2; exit 1; }

DB_USER=$(sed -n 's/^ELYSIUM_DB_USER=//p' "$DB_ENV")
DB_PASSWORD=$(sed -n 's/^ELYSIUM_DB_PASSWORD=//p' "$DB_ENV")
export PGPASSWORD="$DB_PASSWORD"

psql_q() {
  psql -h 127.0.0.1 -U "$DB_USER" -d "$DB_NAME" -tAc "$1"
}

echo "== accounts before =="
psql_q "select count(*) from accounts"

pg_restore --data-only --no-owner -h 127.0.0.1 -U "$DB_USER" -d "$DB_NAME" \
  -t accounts -t account_characters "$DUMP"

# The dump carries explicit ids, so the sequences behind the identity columns
# still point at the old values and would hand out ids that are already taken.
# The schema and table are interpolated as separate identifiers: a nested
# format() would hand back an unquoted "public.accounts", which the outer
# %I then quotes into a single identifier that does not exist.
psql_q "
  SELECT format(
    'SELECT setval(%L, GREATEST(COALESCE((SELECT MAX(%I) FROM %I.%I), 0), 1));',
    pg_get_serial_sequence(format('%I.%I', c.table_schema, c.table_name), c.column_name),
    c.column_name,
    c.table_schema,
    c.table_name
  )
  FROM information_schema.columns c
  WHERE c.table_schema = 'public'
    AND c.is_identity = 'YES'
    AND pg_get_serial_sequence(format('%I.%I', c.table_schema, c.table_name), c.column_name) IS NOT NULL
    AND to_regclass(format('%I.%I', c.table_schema, c.table_name)) IS NOT NULL
" | psql -h 127.0.0.1 -U "$DB_USER" -d "$DB_NAME" -tA > /tmp/elysium-sequence-reset.sql

psql -h 127.0.0.1 -U "$DB_USER" -d "$DB_NAME" -v ON_ERROR_STOP=1 -f /tmp/elysium-sequence-reset.sql
rm -f /tmp/elysium-sequence-reset.sql

echo "== accounts after =="
psql_q "select id, account_name, rights from accounts order by id"
echo "== characters after =="
psql_q "select id, account_id, display_name from account_characters order by id"
echo "== sequences =="
psql_q "
  SELECT c.table_name, c.column_name,
         (SELECT last_value FROM pg_sequences s
           WHERE s.schemaname = c.table_schema AND s.sequencename = c.column_name)
  FROM information_schema.columns c
  WHERE c.table_schema = 'public' AND c.is_identity = 'YES'
  ORDER BY 1
"
