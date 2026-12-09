#!/bin/bash
# Lab 7 setup: certificates, the Go tools, the Docker network and the client container (Playwright's Ubuntu image,
# which carries Chromium and Firefox). Needs Docker and Go 1.27 (or the golang:1.27 image).
set -eu; cd "$(dirname "$0")"
[ -f certs/ca.crt ] || bash gen_certs.sh
[ -x tools/lab7 ] || docker run --rm -v $PWD/tools:/src -w /src -e CGO_ENABLED=0 golang:1.27 go build -o lab7 .
[ -d browse/node_modules/playwright-core ] || (cd browse && npm install playwright-core@1.65.2)
docker network inspect lab7 >/dev/null 2>&1 || docker network create --subnet 172.29.27.0/24 -o com.docker.network.bridge.name=l7br lab7
docker rm -f l7-client >/dev/null 2>&1 || true
docker run -d --name l7-client --net lab7 --ip 172.29.27.30 --cap-add NET_ADMIN --shm-size 64m \
  --add-host allowed.lab.test:172.29.27.20 --add-host blocked.lab.test:172.29.27.20 --add-host other.lab.test:172.29.27.20 \
  -v $PWD:/lab:ro -v $PWD/certs:/certs:ro mcr.microsoft.com/playwright:v1.65.2-noble sleep infinity
