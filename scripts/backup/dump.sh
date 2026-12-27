#!/usr/bin/env bash
# Dumps the inventory schemas and encrypts them on the way to disk, so the
# plain data is never written to the runner. Used by the nightly job and by
# the rehearsal in CI.
#   SUPABASE_DB_URL        database to read
#   BACKUP_AGE_PUBLIC_KEY  age public key to encrypt to
set -euo pipefail
PG_BIN=${PG_BIN:-/usr/lib/postgresql/17/bin}
out="inventory-$(date -u +%Y%m%d-%H%M).dump.age"
"$PG_BIN/pg_dump" "$SUPABASE_DB_URL" --schema=inventory --schema=inventory_private \
  --no-owner --no-privileges --format=custom --compress=9 \
| age -r "$BACKUP_AGE_PUBLIC_KEY" -o "$out"
echo "encrypted backup: $out ($(du -h "$out" | cut -f1))"
