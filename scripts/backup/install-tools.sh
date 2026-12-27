#!/usr/bin/env bash
# Installs the PostgreSQL 17 client and age on an Ubuntu GitHub runner.
# Version 17 matches the Supabase database; a dump made by a newer client may
# not restore with the version 17 tools.
set -euo pipefail
sudo apt-get update -qq
sudo apt-get install -y -qq postgresql-common age >/dev/null
sudo /usr/share/postgresql-common/pgdg/apt.postgresql.org.sh -y >/dev/null
sudo apt-get install -y -qq postgresql-client-17 >/dev/null
/usr/lib/postgresql/17/bin/pg_dump --version
age --version
