#!/bin/bash
# Builds and runs mysql.blood against $MYSQL_HOST, then reads the table with the mysql CLI.
# Drops the users table of $MYSQL_DATABASE: only for a throwaway server.
set -euo pipefail
clang-18 -fsyntax-only -I/usr/include/mysql mysql_layout.c
/opt/blood/blood build --no-cache mysql.blood >build.log 2>&1 || { cat build.log; exit 1; }
sql() { MYSQL_PWD=$MYSQL_PASSWORD mysql -h "$MYSQL_HOST" -u "$MYSQL_USER" --default-character-set=utf8mb4 -N "$MYSQL_DATABASE" -e "$1"; }
sql "DROP TABLE IF EXISTS users"
./build/debug/mysql | tee out.txt

diff out.txt - <<'OUT'
3
-4 |  | 5 | 
1 | Ana Muñoz 🩸 | 9.5 | ana@example.com
9007199254740993 | x'); DROP TABLE users;-- | 7.25 | NULL
expected error 1062: Duplicate entry '1' for key 'users.PRIMARY'
expected error 1064: You have an error in your SQL syntax; check the manual that corresponds to your MySQL server version for the right syntax to use near 'SELEC 1' at line 1
expected error 2034: wrong number of parameters
OUT

diff <(sql "SELECT CONCAT_WS('|', id, name, score, IFNULL(email, 'NULL')) FROM users ORDER BY id") - <<'OUT'
-4||5|
1|Ana Muñoz 🩸|9.5|ana@example.com
3|filtered out|1|NULL
9007199254740993|x'); DROP TABLE users;--|7.25|NULL
OUT
bash unit.sh mysql_server_test
echo "PASS"
