#!/bin/bash
# Lab 8 setup: certificates, the Go tools, the Docker network and the client container (Playwright's Ubuntu image,
# which carries Chromium, Firefox and WebKit, and Node). Needs Docker and the golang:1.27 image.
set -eu; cd "$(dirname "$0")"
[ -f certs/ca.crt ] || docker run --rm -v "$PWD/certs:/c" -v "$PWD/gen_certs.sh:/g.sh:ro" nicolaka/netshoot sh /g.sh
[ -x tools/lab8 ] || docker run --rm -v $PWD/tools:/src -w /src -e CGO_ENABLED=0 golang:1.27 go build -trimpath -o lab8 .
[ -d tokens ] || tools/lab8 tokens -out tokens
[ -d browse/node_modules/playwright-core ] || (cd browse && npm install playwright-core@1.65.2)
docker network inspect lab8 >/dev/null 2>&1 || docker network create --subnet 172.29.28.0/24 -o com.docker.network.bridge.name=l8br lab8
HOSTS=""
for h in h2:10 nginx:11 envoy:12 haproxy:13 caddy:14 node:15 grpc-go:16 grpc-java:17 auth:18 h2b:20 app:11; do
  HOSTS="$HOSTS --add-host ${h%%:*}.lab8.test:172.29.28.${h##*:}"
done
docker rm -f l8-client >/dev/null 2>&1 || true
docker run -d --name l8-client --net lab8 --ip 172.29.28.30 --cap-add NET_ADMIN --shm-size 256m $HOSTS \
  -v $PWD:/lab:ro -v $PWD/certs:/certs:ro -v $PWD/out:/out mcr.microsoft.com/playwright:v1.65.2-noble sleep infinity
