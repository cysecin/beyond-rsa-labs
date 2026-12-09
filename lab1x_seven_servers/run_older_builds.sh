#!/bin/sh
# Run D, TLS only: the same certificate-only configs on older builds that are still published on Docker Hub.
# Usage: sh run_older_builds.sh
set -eu
cd "$(dirname "$0")"; L="$PWD"; mkdir -p out work
NET=pqclab2; docker network create $NET >/dev/null 2>&1 || true
docker run --rm -v "$L":/lab nginx:1.29 sh /lab/gen.sh                      # throwaway test certificate (and tokens)
stop() { docker rm -f srv-nginx srv-httpd srv-haproxy srv-node >/dev/null 2>&1 || true; }
stop; M="-d --network $NET -v $L:/lab:ro"
docker run $M --name srv-nginx   nginx:1.24 nginx -c /lab/conf/nginx-A.conf -g 'daemon off;' >/dev/null
docker run $M --name srv-httpd   httpd:2.4.62 httpd-foreground -f /lab/conf/httpd-A.conf >/dev/null
docker run $M --name srv-haproxy haproxy:2.8 haproxy -f /lab/conf/haproxy-A.cfg >/dev/null
docker run $M --name srv-node    node:20-slim node /lab/conf/server.js >/dev/null
docker run --rm --network $NET nginx:1.29 sh -c 'for s in nginx httpd haproxy node; do
  i=0; until curl -s -o /dev/null -m 2 http://srv-$s:8080/; do i=$((i+1)); [ $i -gt 60 ] && echo "srv-$s did not start" && exit 1; sleep 1; done; done'
docker run --rm --network $NET -v "$L":/lab nginx:1.29 sh /lab/client.sh D "nginx httpd haproxy node"
stop
{
  echo "nginx:   $(docker run --rm nginx:1.24 nginx -V 2>&1 | grep -E 'nginx version|built with|running with' | tr '\n' ' ')"
  echo "httpd:   $(docker run --rm httpd:2.4.62 httpd -v | head -1) ; $(docker run --rm httpd:2.4.62 openssl version)"
  echo "haproxy: $(docker run --rm haproxy:2.8 haproxy -vv 2>&1 | grep -iE '^HAProxy version|Running on (SSL library|OpenSSL) version' | tr '\n' ' ')"
  echo "node:    $(docker run --rm node:20-slim node -p '"Node.js " + process.version + " with OpenSSL " + process.versions.openssl')"
  for i in nginx:1.24 httpd:2.4.62 haproxy:2.8 node:20-slim; do echo "  $i $(docker image inspect --format '{{index .RepoDigests 0}}' $i)"; done
  echo "run at:  $(date -u +%Y-%m-%dT%H:%MZ)"
} > out/run-D_versions.txt
rm -rf work; docker network rm $NET >/dev/null 2>&1 || true
