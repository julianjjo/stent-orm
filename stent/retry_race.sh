#!/bin/bash
# Two processes cause a real deadlock. Both must end well, one of them after starting again, and both
# seats must be of the same person. SQLite has a single write lock, so it has no deadlocks. Run by test.sh.
set -euo pipefail
db=$1
for attempt in 1 2 3 4 5; do
PGOPTIONS='-c client_min_messages=warning' ./build/debug/retry_race "$db" setup | grep -qx done
./build/debug/retry_race "$db" 1 >retry_"$db".1 & one=$!
./build/debug/retry_race "$db" 2 >retry_"$db".2
wait $one
people="SELECT COUNT(DISTINCT person) FROM seats WHERE person > 0"
case $db in
    mysql) people=$(MYSQL_PWD=stent mysql -hmysql -ustent -N stent -e "$people") ;;
    postgres) people=$(psql -XqAt -c "$people") ;;
esac
tries=$(cat retry_"$db".? | grep -cx try)
if [ "$(cat retry_"$db".? | grep -cx done)" != 2 ] || [ "$people" != 1 ]; then
    cat retry_"$db".?; echo "FAILED retry race on $db: $people people in the two seats"; exit 1
fi
# If one of them ended before the other began, there was no deadlock: try again.
[ "$tries" -lt 3 ] || break
[ $attempt != 5 ] || { echo "FAILED retry race on $db: there was no deadlock"; exit 1; }
done
echo "ok     retry race on $db: two bookings in $tries tries"
