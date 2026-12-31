#!/bin/bash
# Asks example/web.blood for things as a browser would. Run by test.sh.
set -euo pipefail
export PGOPTIONS='-c client_min_messages=warning'
psql -Xq -c "DROP TABLE IF EXISTS products" \
    -c "CREATE TABLE products(sku VARCHAR(20) PRIMARY KEY, price DOUBLE PRECISION NOT NULL, stock BIGINT NOT NULL, weight DOUBLE PRECISION)" \
    -c "INSERT INTO products VALUES ('LAMP', 12.5, 1, NULL)"
./build/debug/web 8080 7 & server=$!
for _ in $(seq 50); do grep -q ':1F90 .* 0A ' /proc/net/tcp && break; sleep 0.1; done

ask() { # method, path, wanted status and body
    local got
    exec 3<>/dev/tcp/127.0.0.1/8080
    printf '%s %s HTTP/1.1\r\nHost: shop\r\n\r\n' "$1" "$2" >&3
    got=$(tr -d '\r' <&3 | awk 'NR == 1 { s = $2 } body { print s, $0 } /^$/ { body = 1 }')
    exec 3>&-
    [ "$got" = "$3" ] || { echo "FAILED web: $1 $2 gave '$got' and not '$3'"; exit 1; }
}
ask GET /stock/LAMP "200 1"
ask POST /sell/LAMP "200 sold"
ask POST /sell/LAMP "409 none left"
ask GET /stock/LAMP "200 0"
ask GET /stock/SOFA "404 no such product"
ask GET /nothing "404 no such page"
psql -Xq -c "DROP TABLE products"
ask GET /stock/LAMP "500 sorry" 
wait $server
echo "ok     web example"
