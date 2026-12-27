#!/usr/bin/env bash
# Proves a backup can be restored: builds the test database, dumps it with the
# nightly job's own script and a throwaway key, restores it into an empty
# database and compares the row count of every table. Only for a scratch
# Postgres; it drops and creates its own two databases there.
# It always uses localhost, as the postgres user with password PGPASSWORD.
set -euo pipefail
cd "$(dirname "$0")/../.."
export PG_BIN=${PG_BIN:-/usr/lib/postgresql/17/bin}
export PGPASSWORD=${PGPASSWORD:-ci}
server="postgresql://postgres:$PGPASSWORD@localhost:5432"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT

TEST_DB=backup_source PSQL="$PG_BIN/psql -h localhost -U postgres" bash supabase/tests/run.sh | tail -1

age-keygen -o "$work/backup.key" 2>/dev/null
export SUPABASE_DB_URL="$server/backup_source"
BACKUP_AGE_PUBLIC_KEY=$(age-keygen -y "$work/backup.key"); export BACKUP_AGE_PUBLIC_KEY
bash scripts/backup/check-config.sh
(cd "$work" && bash "$OLDPWD/scripts/backup/dump.sh")

# Same steps as the README. The login accounts come from Supabase's own auth
# schema, so they have to be in place before the inventory data.
target="$server/backup_restored"
"$PG_BIN/psql" "$server/postgres" -q -c "drop database if exists backup_restored" -c "create database backup_restored"
"$PG_BIN/psql" "$target" -q -v ON_ERROR_STOP=1 -f supabase/tests/auth_stub.sql
"$PG_BIN/pg_dump" "$SUPABASE_DB_URL" --data-only --table=auth.users | "$PG_BIN/psql" "$target" -q -v ON_ERROR_STOP=1 >/dev/null
age -d -i "$work/backup.key" "$work"/inventory-*.dump.age > "$work/inventory.dump"
"$PG_BIN/pg_restore" --no-owner --exit-on-error -d "$target" "$work/inventory.dump"

counts() {
  "$PG_BIN/psql" "$1" -At -v ON_ERROR_STOP=1 -c "
    select format('%s.%s %s', schemaname, tablename,
      (xpath('/row/c/text()', query_to_xml(format('select count(*) as c from %I.%I', schemaname, tablename), false, true, '')))[1])
    from pg_tables where schemaname in ('inventory', 'inventory_private') order by 1"
}
counts "$SUPABASE_DB_URL" > "$work/before"; counts "$target" > "$work/after"
diff "$work/before" "$work/after"
[ -s "$work/before" ]
echo "BACKUP RESTORED: $(wc -l < "$work/before") tables, row counts match"
