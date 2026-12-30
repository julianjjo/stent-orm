#!/bin/bash
# Eight processes, each with its own connection, try to use the same codes at the same time.
# Each code must be accepted exactly once, for all of them together. Run by test.sh.
set -euo pipefail
db=$1
codes=200
# SQLite has one write lock, and a process that waits for it more than 5 seconds gives up.
[ "$db" != sqlite ] || codes=50
workers=8
for attempt in 1 2 3 4 5; do
rm -f race.db race_"$db".*
PGOPTIONS='-c client_min_messages=warning' ./build/debug/otp_race "$db" setup $codes
pids=()
for w in $(seq $workers); do
    ./build/debug/otp_race "$db" "$w" $codes >"race_$db.$w" 2>&1 &
    pids+=($!)
done
for p in "${pids[@]}"; do wait "$p" || { cat race_"$db".*; echo "FAILED otp race on $db"; exit 1; }; done

count="SELECT COUNT(*), COUNT(DISTINCT code_id) FROM otp_logins"
case $db in
    sqlite) saved=$(sqlite3 -separator ' ' race.db "$count") ;;
    mysql) saved=$(MYSQL_PWD=stent mysql -hmysql -ustent -N stent -e "$count" | tr '\t' ' ') ;;
    postgres) saved=$(psql -XqAt -F' ' -c "$count") ;;
esac
accepted=$(cat race_"$db".* | awk '/^accepted / { n += $2; if ($2) w++ } END { print n, w }')
if [ "$saved" != "$codes $codes" ] || [ "${accepted% *}" != $codes ]; then
    echo "FAILED otp race on $db: $codes codes, logins and distinct codes saved: $saved, accepted and winning processes: $accepted"
    exit 1
fi
# If one process used every code before the others got to them, there was no race: try again.
[ "${accepted#* }" -lt 2 ] || break
[ $attempt != 5 ] || { echo "FAILED otp race on $db: the processes never competed"; exit 1; }
done
echo "ok     otp race on $db: $codes codes used once each, by ${accepted#* } of $workers processes"
