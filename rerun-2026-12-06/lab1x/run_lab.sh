#!/bin/sh
# CysecIn PQC research, Lab 1x re-run (6 Dec 2026): the same tokens and TLS checks against the newest release of
# seven web servers, plus the newest release of three LTS lines (NGINX stable, HAProxy LTS, Node.js 24 LTS).
# Versions: ../VERSIONS.md. Needs only Docker. Usage: sh run_lab.sh   Results land in ./out
set -eu
cd "$(dirname "$0")"; L="$PWD"; mkdir -p out work
NET=pqclab6; docker network create $NET >/dev/null 2>&1 || true
IMG_NGINX=nginx:1.31.10; IMG_HTTPD=httpd:2.4.71; IMG_HAPROXY=haproxy:3.5.0; IMG_ENVOY=envoyproxy/envoy:v1.40.2
IMG_CADDY=caddy:2.11.9; IMG_NODE=node:26.14.0-slim; IMG_TOMCAT=tomcat:11.0.29
IMG_NGINX130=nginx:1.30.8; IMG_HAPROXY34=haproxy:3.4.9; IMG_NODE24=node:24.23.0-slim; IMG_PY=python:3.15.2-slim; IMG_PW=mcr.microsoft.com/playwright:v1.65.2-noble
ALL="nginx httpd haproxy envoy caddy node tomcat nginx130 haproxy34 node24"
stop() { for s in $ALL; do docker rm -f srv-$s >/dev/null 2>&1 || true; done; }
start() {   # $1 = A (stock limits) or B (each server's own setting at 64 KiB)
  R=$1; M="-d --network $NET -v $L:/lab:ro"
  a() { echo "--network-alias $1.lab.test"; }
  docker run $M $(a nginx)    --name srv-nginx    $IMG_NGINX    nginx -c /lab/conf/nginx-$R.conf -g 'daemon off;' >/dev/null
  docker run $M $(a nginx130) --name srv-nginx130 $IMG_NGINX130 nginx -c /lab/conf/nginx-$R.conf -g 'daemon off;' >/dev/null
  docker run $M $(a httpd)    --name srv-httpd    $IMG_HTTPD    httpd-foreground -f /lab/conf/httpd-$R.conf >/dev/null
  docker run $M $(a haproxy)  --name srv-haproxy  $IMG_HAPROXY  haproxy -f /lab/conf/haproxy-$R.cfg >/dev/null
  docker run $M $(a haproxy34) --name srv-haproxy34 $IMG_HAPROXY34 haproxy -f /lab/conf/haproxy-$R.cfg >/dev/null
  docker run $M $(a envoy)    --name srv-envoy    $IMG_ENVOY    envoy -c /lab/conf/envoy-$R.yaml --log-level warn >/dev/null
  docker run $M $(a caddy)    --name srv-caddy    $IMG_CADDY    caddy run --config /lab/conf/Caddyfile-$R --adapter caddyfile >/dev/null
  MAXENV=""; [ "$R" = B ] && MAXENV="-e MAX=65536"
  docker run $M $MAXENV $(a node)   --name srv-node   $IMG_NODE   node /lab/conf/server.js >/dev/null
  docker run $M $MAXENV $(a node24) --name srv-node24 $IMG_NODE24 node /lab/conf/server.js >/dev/null
  docker run $M $(a tomcat) --name srv-tomcat -v $L/conf/tomcat-$R.xml:/usr/local/tomcat/conf/server.xml:ro \
    -v $L/conf/docroot:/usr/local/tomcat/webapps/ROOT:ro $IMG_TOMCAT catalina.sh run >/dev/null
  docker run --rm --network $NET $IMG_NGINX sh -c "for s in $ALL; do
    i=0; until curl -s -o /dev/null -m 2 http://srv-\$s:8080/; do i=\$((i+1)); [ \$i -gt 90 ] && echo \"srv-\$s did not start\" && exit 1; sleep 1; done; done"
  docker logs srv-tomcat 2>&1 | grep -E 'ProtocolHandler|SSL|OpenSSL|JSSE' > out/run-${R}_tomcat_log.txt || true
}
stop
docker run --rm -v "$L":/lab $IMG_NGINX sh /lab/gen.sh                      # tokens + throwaway test certificate
for R in A B; do
  start $R
  docker run --rm --network $NET -v "$L":/lab $IMG_PY python3 /lab/headers.py $R   # token headers + exact cut-offs
  docker run --rm --network $NET -v "$L":/lab $IMG_NGINX sh /lab/client.sh $R      # TLS key exchange
  if [ "$R" = A ]; then   # Browser run: Chromium with a session split into cookies under 4,096 B (conf/login.js)
    docker run -d --network $NET -v $L:/lab:ro --network-alias login.lab.test --name srv-login $IMG_NODE node /lab/conf/login.js >/dev/null
    sleep 2
    # Playwright 1.65.2 is installed on the host (../pw), since containers here have no route to the npm registry.
    docker run --rm --network $NET -v "$L":/lab -v "$L/../pw":/pw:ro -w /pw -e OUT=/lab/out/run-A_browser_split.csv $IMG_PW \
      sh -c 'cp /lab/browser_split.js /tmp/ && NODE_PATH=/pw/node_modules node /tmp/browser_split.js' > out/run-A_browser_version.txt
    docker rm -f srv-login >/dev/null
  fi
  stop
done
# Run C, TLS only: Envoy again with one tls_params line that lists the hybrid group (conf/envoy-hybrid.yaml).
docker run -d --network $NET -v $L:/lab:ro --name srv-envoy $IMG_ENVOY envoy -c /lab/conf/envoy-hybrid.yaml --log-level warn >/dev/null
docker run --rm --network $NET $IMG_NGINX sh -c 'i=0; until curl -s -o /dev/null -m 2 http://srv-envoy:8080/; do i=$((i+1)); [ $i -gt 60 ] && exit 1; sleep 1; done'
docker run --rm --network $NET -v "$L":/lab $IMG_NGINX sh /lab/client.sh C envoy
stop
{
  echo "nginx:     $(docker run --rm $IMG_NGINX nginx -V 2>&1 | grep -E 'nginx version|built with|running with' | tr '\n' ' ') ; $(docker run --rm $IMG_NGINX openssl version)"
  echo "nginx130:  $(docker run --rm $IMG_NGINX130 nginx -V 2>&1 | grep -E 'nginx version|built with|running with' | tr '\n' ' ') ; $(docker run --rm $IMG_NGINX130 openssl version)"
  echo "httpd:     $(docker run --rm $IMG_HTTPD httpd -v | head -1) ; $(docker run --rm $IMG_HTTPD sh -c 'dpkg-query -W -f "\${Package} \${Version}" libssl3t64 2>/dev/null || dpkg-query -W -f "\${Package} \${Version}" libssl3')"
  echo "haproxy:   $(docker run --rm $IMG_HAPROXY haproxy -vv 2>&1 | grep -iE '^HAProxy version|Running on (SSL library|OpenSSL) version' | tr '\n' ' ')"
  echo "haproxy34: $(docker run --rm $IMG_HAPROXY34 haproxy -vv 2>&1 | grep -iE '^HAProxy version|Running on (SSL library|OpenSSL) version' | tr '\n' ' ')"
  echo "envoy:     $(docker run --rm $IMG_ENVOY envoy --version 2>&1 | grep -i version | head -1)"
  echo "caddy:     $(docker run --rm $IMG_CADDY caddy version) ; $(docker run --rm $IMG_CADDY caddy build-info | grep -m1 '^go')"
  echo "node:      $(docker run --rm $IMG_NODE node -p '"Node.js " + process.version + " with OpenSSL " + process.versions.openssl')"
  echo "node24:    $(docker run --rm $IMG_NODE24 node -p '"Node.js " + process.version + " with OpenSSL " + process.versions.openssl')"
  echo "tomcat:    $(docker run --rm $IMG_TOMCAT sh -c 'catalina.sh version 2>/dev/null | grep -E "Server number|JVM Version" | tr "\n" " "')"
  echo "clients:   $(docker run --rm $IMG_NGINX openssl version) ; $(docker run --rm $IMG_PY python3 -V)"
  echo "images:"; for i in $IMG_PW $IMG_PY $IMG_NGINX $IMG_NGINX130 $IMG_HTTPD $IMG_HAPROXY $IMG_HAPROXY34 $IMG_ENVOY $IMG_CADDY $IMG_NODE $IMG_NODE24 $IMG_TOMCAT; do
    echo "  $i $(docker image inspect --format '{{index .RepoDigests 0}}' $i 2>/dev/null)"; done
  echo "host cpu:  $(grep -m1 'model name' /proc/cpuinfo | sed 's/.*: //') ; kernel $(uname -r) ; docker $(docker version --format '{{.Server.Version}}')"
  echo "run at:    $(date -u +%Y-%m-%dT%H:%MZ)"
} > out/versions.txt
rm -rf work
docker network rm $NET >/dev/null 2>&1 || true
echo "Done. Results in $L/out"
