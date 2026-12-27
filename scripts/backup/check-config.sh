#!/usr/bin/env bash
# Checks the two backup secrets before anything connects, and names every
# problem in one run. Never prints a secret's value.
set -uo pipefail
bad=0
fail() { echo "::error title=Nightly backup is not set up::$1"; bad=1; }

url=${SUPABASE_DB_URL:-}
key=${BACKUP_AGE_PUBLIC_KEY:-}

if [ -z "$url" ]; then
  fail "Repository secret SUPABASE_DB_URL is missing. Add the Session pooler connection string from Supabase, Connect, with the database password filled in."
else
  case "$url" in
    postgres://*|postgresql://*) ;;
    *) fail "SUPABASE_DB_URL must start with postgresql://. Copy the Session pooler connection string, not the project's https address." ;;
  esac
  case "$url" in
    *'[YOUR-PASSWORD]'*) fail "SUPABASE_DB_URL still has the [YOUR-PASSWORD] placeholder. Replace it with the database password." ;;
  esac
  case "$url" in
    *@db.*.supabase.co*) fail "SUPABASE_DB_URL is the direct connection, which GitHub's servers can't reach over IPv4. Use the Session pooler string." ;;
    *pooler.supabase.com:6543*) fail "SUPABASE_DB_URL is the Transaction pooler (port 6543), which pg_dump can't use. Use the Session pooler string (port 5432)." ;;
  esac
fi

if [ -z "$key" ]; then
  fail "Repository secret BACKUP_AGE_PUBLIC_KEY is missing. Add the public key (starts with age1) that age-keygen printed."
else
  case "$key" in
    age1*) ;;
    AGE-SECRET-KEY-*) fail "BACKUP_AGE_PUBLIC_KEY holds the private key. Delete the secret, make a new key pair, and add only the public key (starts with age1)." ;;
    *) fail "BACKUP_AGE_PUBLIC_KEY must be the public key, which starts with age1." ;;
  esac
fi
exit $bad
