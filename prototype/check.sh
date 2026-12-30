#!/bin/bash
# Builds and runs sqlite.blood, then reads the file it wrote with the sqlite3 CLI.
set -euo pipefail
/opt/blood/blood build --no-cache sqlite.blood >build.log 2>&1 || { cat build.log; exit 1; }
rm -f demo.db
./build/debug/sqlite | tee out.txt

diff out.txt - <<'EOF'
2
1 | Ana Muñoz 🩸 | 9.5 | ana@example.com
9007199254740993 | x'); DROP TABLE users;-- | 7.25 | NULL
expected error 19: UNIQUE constraint failed: users.id
expected error 1: near "SELEC": syntax error
EOF

diff <(sqlite3 demo.db "SELECT id, name, score, typeof(email) FROM users; PRAGMA integrity_check;") - <<'EOF'
1|Ana Muñoz 🩸|9.5|text
3|filtered out|1.0|null
9007199254740993|x'); DROP TABLE users;--|7.25|null
ok
EOF
echo "PASS"
