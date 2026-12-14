#!/usr/bin/env bash
# Runs the database tests on a throwaway local PostgreSQL database.
# Usage: PGHOST=... PGPORT=... supabase/tests/run.sh
set -euo pipefail
cd "$(dirname "$0")/.."
db="albab_test_$$"
createdb "$db"
trap 'dropdb "$db"' EXIT
PGOPTIONS="-c client_min_messages=warning" psql -d "$db" -q -t -v ON_ERROR_STOP=1 -f tests/local_stubs.sql -f schema.sql -f tests/flow_test.sql | grep -v '^\s*$' | tail -1
