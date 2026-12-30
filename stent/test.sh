#!/bin/bash
# Tests the ORM and runs the example on the three databases. Run by compose.yml.
set -euo pipefail
# Blood looks for modules next to the program, so everything goes in one directory.
work=$(mktemp -d)
cp /repo/stent/* /repo/example/* /repo/prototype/unit.sh "$work"
cd "$work"
clang-18 -fsyntax-only -I/usr/include/mysql mysql_layout.c

/opt/blood/blood build --no-cache main.blood >build.log 2>&1 || { cat build.log; exit 1; }
# Blood reports type errors in imported modules as warnings and compiles them anyway.
if grep -A5 '^warning\[' build.log; then echo "FAILED: type errors in a module"; exit 1; fi

cat >want.txt <<'OUT'
0 row(s)
0 row(s)
0 row(s)
1 row(s)
1 row(s)
duplicate
1 row(s)
Ana Muñoz
sold
none left
LAMP 12.5, in stock: 0
OUT
for db in sqlite mysql postgres; do
    ./build/debug/main $db >got.txt
    diff want.txt got.txt
    echo "ok     example on $db"
done

bash unit.sh shop_test stent_test stent_sqlite_test stent_mysql_test stent_postgres_test
