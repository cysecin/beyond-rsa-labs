#!/bin/bash
# Phase B3, the server-side fix: restart servers with a 65,536-byte HTTP/2 header table where they have a setting for
# it (Envoy hpack_table_size, HAProxy tune.h2.header-table-size, Node headerTableSize), confirm what they now offer,
# repeat the Chromium wire runs, then restore the defaults.
cd "$(dirname "$0")"
mkdir -p out/B/fix
C="-v $PWD/certs:/certs:ro -v $PWD/servers:/srv:ro --net lab8"
docker rm -f l8-envoy l8-haproxy l8-node >/dev/null 2>&1
docker run -d --name l8-envoy $C --ip 172.29.28.12 envoyproxy/envoy:v1.37-latest -c /srv/envoy-table64k.yaml --log-level warn >/dev/null
docker run -d --name l8-haproxy $C --ip 172.29.28.13 haproxy:3.2 haproxy -f /srv/haproxy-table64k.cfg >/dev/null
docker run -d --name l8-node $C --ip 172.29.28.15 node:24-slim node /srv/node-server-table64k.js >/dev/null
sleep 4
for s in envoy haproxy node; do docker exec l8-client /lab/tools/lab8 settings -addr $s.lab8.test:443 -sni $s.lab8.test -label $s; done > out/B/fix/settings_h2.jsonl
for T in none ES256 ML-DSA-44 ML-DSA-65 ML-DSA-87; do
  for s in envoy haproxy node; do ./wire.sh $s h2 $T B/fix >/dev/null; done
done
servers/start.sh >/dev/null
echo PHASE_B3_DONE
