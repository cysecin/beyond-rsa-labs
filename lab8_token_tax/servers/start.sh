#!/bin/bash
# Starts the Phase B servers on the lab8 network, each at its own address, all with the lab certificate.
cd "$(dirname "$0")/.."
docker rm -f l8-nginx l8-envoy l8-haproxy l8-caddy l8-node >/dev/null 2>&1
C="-v $PWD/certs:/certs:ro -v $PWD/servers:/srv:ro --net lab8"
docker run -d --name l8-nginx $C --ip 172.29.28.11 -v $PWD/servers/nginx.conf:/etc/nginx/nginx.conf:ro nginx:1.29
docker run -d --name l8-envoy $C --ip 172.29.28.12 envoyproxy/envoy:v1.37-latest -c /srv/envoy.yaml --log-level warn
docker run -d --name l8-haproxy $C --ip 172.29.28.13 haproxy:3.2 haproxy -f /srv/haproxy.cfg
docker run -d --name l8-caddy $C --ip 172.29.28.14 caddy:2 caddy run --config /srv/Caddyfile --adapter caddyfile
docker run -d --name l8-node $C --ip 172.29.28.15 node:24-slim node /srv/node-server.js
