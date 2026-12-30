#!/bin/bash
# Eight processes apply the migrations of the example at the same time, five times. Together they must
# apply each one once, and none can fail. Run by test.sh.
set -euo pipefail
db=$1
workers=8
sql() {
    case $db in
        sqlite) sqlite3 -separator ' ' app.db "$1" ;;
        mysql) MYSQL_PWD=stent mysql -hmysql -ustent -N stent -e "$1" | tr '\t' ' ' ;;
        postgres) PGOPTIONS='-c client_min_messages=warning' psql -XqAt -F' ' -c "$1" ;;
    esac
}
for attempt in 1 2 3 4 5; do
    sql "DROP TABLE IF EXISTS stent_migrations"
    sql "DROP TABLE IF EXISTS plans"
    pids=()
    for w in $(seq $workers); do
        ./build/debug/migrate "$db" >"migrate_$db.$w" 2>&1 &
        pids+=($!)
    done
    for p in "${pids[@]}"; do wait "$p" || { cat migrate_"$db".*; echo "FAILED migrations race on $db"; exit 1; }; done
    applied=$(cat migrate_"$db".* | awk '/^applied / { n += $2 } END { print n }')
    saved=$(sql "SELECT COUNT(*), SUM(seats) FROM plans")
    if [ "$applied" != 3 ] || [ "$saved" != "2 11" ]; then
        echo "FAILED migrations race on $db: 3 migrations, applied $applied, plans and seats: $saved"; exit 1
    fi
done
sql "DROP TABLE stent_migrations"
sql "DROP TABLE plans"
echo "ok     migrations race on $db: each one applied once by $workers processes"
