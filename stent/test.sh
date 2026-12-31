#!/bin/bash
# Tests the ORM and runs the example on the three databases. Run by compose.yml.
set -euo pipefail

# Blood looks for modules next to the program, so everything goes in one directory. The unit
# tests get another one, to run at the same time as the examples.
work() { local d; d=$(mktemp -d); cp /repo/stent/* /repo/example/* /repo/prototype/unit.sh "$d"; echo "$d"; }

units=$(work)
(cd "$units" && bash unit.sh $(basename -s .blood ./*_test.blood)) >"$units/out.txt" 2>&1 &
unit_pid=$!
# If an example fails first, do not leave without the result of the unit tests.
trap 'code=$?; wait $unit_pid || code=1; cat "$units/out.txt"; exit $code' EXIT

cd "$(work)"
clang-18 -fsyntax-only -I/usr/include/mysql mysql_layout.c

# --no-parallel: over some 200 functions the compiler generates code in parallel, and can then lose
# the methods of a `dyn Database`.
build() {
    bash check_calls.sh "$1.blood"
    /opt/blood/blood build --no-cache --no-parallel "$1.blood" >"$1.log" 2>&1 || { cat "$1.log"; exit 1; }
    # Blood reports type errors in imported modules as warnings and compiles them anyway.
    if grep -A5 '^warning\[' "$1.log"; then echo "FAILED: type errors in a module"; exit 1; fi
}
build main
[ "$(./build/debug/main version)" = "$(sed -n 's/^## \([0-9.]*\).*/\1/p' /repo/CHANGELOG.md | head -1)" ] || { echo "FAILED: stent.VERSION is not the newest one in CHANGELOG.md"; exit 1; }
build otp_race
build pooled
build migrate
build retry_race
build orders
build web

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
cat >want_orders.txt <<'OUT'
Ana: 50 70
Bob:
Eva: 20
10 of Ana
11 of Eva
12 of Ana
13 of nobody
OUT
./build/debug/orders >got.txt
diff want_orders.txt got.txt
echo "ok     relations example"
for db in sqlite mysql postgres; do
    ./build/debug/main $db >got.txt
    diff want.txt got.txt
    echo "ok     example on $db"
    bash otp_race.sh $db
done
for db in mysql postgres; do
    [ "$(./build/debug/pooled $db)" = "1000 requests, lamps sold: 1" ] || { echo "FAILED pool on $db"; exit 1; }
    echo "ok     pool on $db"
    ./build/debug/pooled $db log 2>log.txt >/dev/null
    [ "$(grep -c ' ms: UPDATE .products. SET .stock. = ' log.txt)" = 1000 ] || { head log.txt; echo "FAILED log on $db"; exit 1; }
    echo "ok     log on $db"
done
# Not at the same time as the unit tests, which use the same table for their own migrations.
wait $unit_pid
for db in sqlite mysql postgres; do bash migrate_race.sh $db; done
for db in mysql postgres; do bash retry_race.sh $db; done
bash web.sh
