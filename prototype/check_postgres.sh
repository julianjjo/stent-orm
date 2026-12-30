#!/bin/bash
# Builds and runs postgres.blood against $PGHOST, then reads the table with psql.
# Drops the users table of $PGDATABASE: only for a throwaway server.
set -euo pipefail
/opt/blood/blood build --no-cache postgres.blood >build.log 2>&1 || { cat build.log; exit 1; }
sql() { PGOPTIONS='-c client_min_messages=warning' psql -X -v ON_ERROR_STOP=1 -qAt -c "$1"; }
sql "DROP TABLE IF EXISTS users"
./build/debug/postgres | tee out.txt

diff out.txt - <<'OUT'
3
-4 |  | 5 | 
1 | Ana Muñoz 🩸 | 9.5 | ana@example.com
9007199254740993 | x'); DROP TABLE users;-- | 7.25 | NULL
expected error 23505: duplicate key value violates unique constraint "users_pkey"
expected error 42601: syntax error at or near "SELEC"
expected error 08P01: bind message supplies 0 parameters, but prepared statement "" requires 1
expected error 42804: the columns do not match the model
OUT

diff <(sql "SELECT id, name, score, coalesce(email, 'NULL') FROM users ORDER BY id") - <<'OUT'
-4||5|
1|Ana Muñoz 🩸|9.5|ana@example.com
3|filtered out|1|NULL
9007199254740993|x'); DROP TABLE users;--|7.25|NULL
OUT
bash unit.sh postgres_server_test
echo "PASS"
