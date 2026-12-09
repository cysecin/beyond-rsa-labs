#!/bin/sh
# CysecIn PQC 2027 Research, Recorded Lab #1 extended: the same post-quantum tokens against seven common web servers.
# Needs only Docker. Usage: sh run_lab.sh      Results land in ./out
set -eu
cd "$(dirname "$0")"; L="$PWD"; mkdir -p out work
NET=pqclab2; docker network create $NET >/dev/null 2>&1 || true
IMG_NGINX=nginx:1.29; IMG_HTTPD=httpd:2.4; IMG_HAPROXY=haproxy:3.2; IMG_ENVOY=envoyproxy/envoy:v1.36-latest
IMG_CADDY=caddy:2; IMG_NODE=node:24-slim; IMG_TOMCAT=tomcat:11.0
stop() { docker rm -f srv-nginx srv-httpd srv-haproxy srv-envoy srv-caddy srv-node srv-tomcat >/dev/null 2>&1 || true; }
start() {   # $1 = A (stock limits) or B (each server's own setting at 64 KiB)
  R=$1; M="-d --network $NET -v $L:/lab:ro"
  docker run $M --name srv-nginx   $IMG_NGINX nginx -c /lab/conf/nginx-$R.conf -g 'daemon off;' >/dev/null
  docker run $M --name srv-httpd   $IMG_HTTPD httpd-foreground -f /lab/conf/httpd-$R.conf >/dev/null
  docker run $M --name srv-haproxy $IMG_HAPROXY haproxy -f /lab/conf/haproxy-$R.cfg >/dev/null
  docker run $M --name srv-envoy   $IMG_ENVOY envoy -c /lab/conf/envoy-$R.yaml --log-level warn >/dev/null
  docker run $M --name srv-caddy   $IMG_CADDY caddy run --config /lab/conf/Caddyfile-$R --adapter caddyfile >/dev/null
  MAXENV=""; [ "$R" = B ] && MAXENV="-e MAX=65536"
  docker run $M $MAXENV --name srv-node $IMG_NODE node /lab/conf/server.js >/dev/null
  docker run $M --name srv-tomcat -v $L/conf/tomcat-$R.xml:/usr/local/tomcat/conf/server.xml:ro \
    -v $L/conf/docroot:/usr/local/tomcat/webapps/ROOT:ro $IMG_TOMCAT catalina.sh run >/dev/null
  # Wait until every server answers a plain request.
  docker run --rm --network $NET $IMG_NGINX sh -c 'for s in nginx httpd haproxy envoy caddy node tomcat; do
    i=0; until curl -s -o /dev/null -m 2 http://srv-$s:8080/; do i=$((i+1)); [ $i -gt 60 ] && echo "srv-$s did not start" && exit 1; sleep 1; done; done'
}
stop
docker run --rm -v "$L":/lab $IMG_NGINX sh /lab/gen.sh                      # tokens + throwaway test certificate
for R in A B; do
  start $R
  docker run --rm --network $NET -v "$L":/lab python:3.13-slim python3 /lab/headers.py $R   # token headers + exact cut-offs
  docker run --rm --network $NET -v "$L":/lab $IMG_NGINX sh /lab/client.sh $R              # TLS key exchange
  stop
done
# Run C, TLS only: Envoy again with one tls_params line that lists the hybrid group (conf/envoy-hybrid.yaml).
docker run -d --network $NET -v $L:/lab:ro --name srv-envoy $IMG_ENVOY envoy -c /lab/conf/envoy-hybrid.yaml --log-level warn >/dev/null
docker run --rm --network $NET $IMG_NGINX sh -c 'i=0; until curl -s -o /dev/null -m 2 http://srv-envoy:8080/; do i=$((i+1)); [ $i -gt 60 ] && exit 1; sleep 1; done'
docker run --rm --network $NET -v "$L":/lab $IMG_NGINX sh /lab/client.sh C envoy
stop
# What each server is, exactly.
{
  echo "nginx:   $(docker run --rm $IMG_NGINX nginx -V 2>&1 | grep -E 'nginx version|built with' | tr '\n' ' ')"
  echo "httpd:   $(docker run --rm $IMG_HTTPD httpd -v | head -1) ; $(docker run --rm $IMG_HTTPD sh -c 'dpkg-query -W -f "\${Package} \${Version}" libssl3t64 2>/dev/null || dpkg-query -W -f "\${Package} \${Version}" libssl3')"
  echo "haproxy: $(docker run --rm $IMG_HAPROXY haproxy -vv 2>&1 | grep -E '^HAProxy version|Running on SSL library version' | tr '\n' ' ')"
  echo "envoy:   $(docker run --rm $IMG_ENVOY envoy --version 2>&1 | grep -i version | head -1)"
  echo "caddy:   $(docker run --rm $IMG_CADDY caddy version) ; $(docker run --rm $IMG_CADDY caddy build-info | grep -m1 '^go')"
  echo "node:    $(docker run --rm $IMG_NODE node -p '"Node.js " + process.version + " with OpenSSL " + process.versions.openssl')"
  echo "tomcat:  $(docker run --rm $IMG_TOMCAT sh -c 'catalina.sh version 2>/dev/null | grep -E "Server number|JVM Version" | tr "\n" " "')"
  echo "clients: $(docker run --rm $IMG_NGINX openssl version) ; $(docker run --rm python:3.13-slim python3 -V)"
  echo "images:"; for i in python:3.13-slim $IMG_NGINX $IMG_HTTPD $IMG_HAPROXY $IMG_ENVOY $IMG_CADDY $IMG_NODE $IMG_TOMCAT; do
    echo "  $i $(docker image inspect --format '{{index .RepoDigests 0}}' $i 2>/dev/null)"; done
  echo "run at:  $(date -u +%Y-%m-%dT%H:%MZ)"
} > out/versions.txt
rm -rf work
docker network rm $NET >/dev/null 2>&1 || true
echo "Done. Results in $L/out"
