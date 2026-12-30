#!/bin/bash
# Makes the throwaway certificates of the tests in /certs. Run by compose.yml.
set -euo pipefail
cd /certs
# The servers may be using them already.
[ ! -f done ] || exit 0
for ca in ca other-ca; do
    openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=stent test $ca" -keyout $ca.key -out $ca.pem 2>/dev/null
done
openssl req -newkey rsa:2048 -nodes -subj "/CN=stent test server" -keyout server.key -out server.csr 2>/dev/null
openssl x509 -req -in server.csr -CA ca.pem -CAkey ca.key -CAcreateserial -days 3650 -out server.pem \
    -extfile <(echo "subjectAltName = DNS:mysql, DNS:postgres") 2>/dev/null
# Both servers run as user 999, and only accept a key that nobody else can read.
chown 999 server.key
chmod 600 ./*.key
touch done
