#!/bin/sh
# CysecIn PQC research, Lab #3 re-run (6 Dec 2026): post-quantum certificates in the TLS handshake on NGINX 1.31.10 with
# OpenSSL 3.5.9 and Chromium 159; dual-certificate settings; three quick checks; and the
# round trip a large chain adds, timed through a packet delay line (this VM's kernel has no netem).
# Versions: ../VERSIONS.md. Needs only Docker, plus ../pw (Playwright 1.65.2) and the Ubuntu LTS images that
# ../lab1x/lts/build_images.sh builds. Usage: sh run.sh   (RUNS=30 timed connections per chain and link)   Output: ./out
set -eu
cd "$(dirname "$0")"; L="$PWD"
IMG_NGINX=nginx:1.31.10; IMG_PY=python:3.15.2-slim; IMG_PW=mcr.microsoft.com/playwright:v1.65.2-noble
IMG_U2404=lts/ubuntu2404:1; IMG_U2204=lts/ubuntu2204:1
NET=pqclab3; RUNS=${RUNS:-30}; C="l3-srv l3-classic l3-hello l3-cli l3-delay"
# The server runs CUBIC, Linux's default congestion control. This lab VM defaults to BBR and lets a container's network
# namespace pick only "reno bbr", so the run adds cubic to the VM's allowed list and puts the list back when it ends.
CCA=/proc/sys/net/ipv4/tcp_allowed_congestion_control; ORIG_CCA=""
clean() { docker rm -f $C >/dev/null 2>&1 || true; docker network rm $NET >/dev/null 2>&1 || true
  if [ -n "$ORIG_CCA" ]; then echo "$ORIG_CCA" > $CCA; fi; }
clean; trap clean EXIT
rm -rf out work; mkdir -p out work
docker network create $NET >/dev/null
echo "start: $(date -u +%H:%M:%SZ)"

# 1. Certificates: one chain per algorithm (as on 4 Dec), then the classical chain with P-384 CAs
docker run --rm -v "$L":/lab $IMG_NGINX sh /lab/gen_certs.sh > out/gen_certs.log 2>&1
docker run --rm -v "$L":/lab $IMG_NGINX sh /lab/gen_p384.sh >> out/gen_certs.log 2>&1
# 2. Does NGINX load an SLH-DSA server certificate?
docker run --rm -v "$L":/lab:ro $IMG_NGINX nginx -t -c /lab/conf/slh.conf > out/slh-dsa_nginx_load.txt 2>&1 || true
# 3. The lab server (CUBIC, Linux's default congestion control), and a classical-only server as Ubuntu 24.04 ships it
if [ -w $CCA ] && ! grep -qw cubic $CCA; then ORIG_CCA=$(cat $CCA); echo "$ORIG_CCA cubic" > $CCA; fi
docker run -d --name l3-srv --network $NET --network-alias lab.test -v "$L":/lab:ro $IMG_NGINX \
  nginx -c /lab/conf/nginx.conf -g 'daemon off;' >/dev/null
docker run --rm --privileged --network container:l3-srv $IMG_PY sh -c 'printf cubic > /proc/sys/net/ipv4/tcp_congestion_control'
if [ -n "$ORIG_CCA" ]; then echo "$ORIG_CCA" > $CCA; ORIG_CCA=""; fi
docker run -d --name l3-classic --network $NET --network-alias classic.lab.test -v "$L":/lab:ro --entrypoint sh \
  $IMG_U2404 /lab/classic.sh >/dev/null
docker run --rm --network $NET $IMG_NGINX sh -c 'for h in lab.test:8461 classic.lab.test:443; do i=0
  until curl -sk -o /dev/null -m 2 https://$h/; do i=$((i+1)); [ $i -gt 30 ] && echo "$h did not start" && exit 1; sleep 1; done; done'
echo "servers up: $(date -u +%H:%M:%SZ)"
# 4. Bytes on the wire: OpenSSL 3.5.9 s_client, 3 runs per line
docker run --rm --network $NET -v "$L":/lab $IMG_NGINX sh /lab/client.sh > out/client.log 2>&1
# 5. The three checks: OpenSSL 3.5.9 and curl 8.14.1 (nginx:1.31.10 image), then the OpenSSL Ubuntu 24.04 and
#    22.04 LTS ship. curl trusts the lab root through CURL_CA_BUNDLE, so the command line is unchanged.
docker run --rm --network $NET -v "$L":/lab -e CURL_CA_BUNDLE=/lab/work/EC-P384CA/root.crt $IMG_NGINX sh /lab/checks.sh openssl359
docker run --rm --network $NET -v "$L":/lab --entrypoint sh $IMG_U2404 /lab/checks.sh openssl3013_ubuntu2404
docker run --rm --network $NET -v "$L":/lab --entrypoint sh $IMG_U2204 /lab/checks.sh openssl302_ubuntu2204
# 6. Chromium 159: the handshake per chain, the trust test, and the ClientHello it sends
PW="docker run --rm --network $NET -v $L:/lab -v $L/../pw:/pw:ro $IMG_PW"
$PW node /lab/browser.js > out/browser.log 2>&1
$PW node /lab/browser_trust.js >> out/browser.log 2>&1
docker run -d --name l3-hello --network $NET --network-alias hello.lab.test -v "$L":/lab:ro $IMG_NGINX openssl s_server \
  -accept 8499 -naccept 1 -trace -www -cert /lab/work/EC-P384CA/leaf.crt -key /lab/work/EC-P384CA/leaf.key >/dev/null
sleep 2; $PW node /lab/browser_hello.js >> out/browser.log 2>&1; sleep 1
docker logs l3-hello > out/chromium_clienthello_trace.txt 2>&1
echo "browser done: $(date -u +%H:%M:%SZ)"
# 7. Round trips, timed. The client container has no network but the delay line's tun0, so every packet between it and
#    the lab server crosses delayline.py. Links: 0, 50 and 100 ms round trip, RUNS new connections per chain each.
docker run -d --name l3-cli --network none -v "$L":/lab $IMG_PY sleep infinity >/dev/null
SPID=$(docker inspect -f '{{.State.Pid}}' l3-srv); CPID=$(docker inspect -f '{{.State.Pid}}' l3-cli)
for RTT in 0 50 100; do
  docker run -d --name l3-delay --privileged --pid host --network none -v "$L":/lab $IMG_PY \
    python3 -u /lab/delayline.py $SPID $CPID $((RTT / 2)) /lab/out/packets_rtt${RTT}ms.csv >/dev/null
  i=0; until docker logs l3-delay 2>&1 | grep -q ready; do
    i=$((i+1)); [ $i -gt 30 ] && docker logs l3-delay && exit 1; sleep 1; done
  [ $RTT = 50 ] && docker exec l3-srv sh -c 'echo "congestion control: $(cat /proc/sys/net/ipv4/tcp_congestion_control); tun0 MTU: $(cat /sys/class/net/tun0/mtu); initial window: kernel default (no initcwnd route option)"' > out/server_tcp.txt
  docker exec l3-cli python3 /lab/rtt.py /lab/out/rtt_${RTT}ms.csv $RUNS "${RTT} ms"
  docker stop -t 5 l3-delay >/dev/null; docker rm l3-delay >/dev/null
done
echo "timing done: $(date -u +%H:%M:%SZ)"
# 8. Versions
{
  echo "run at: $(date -u +%Y-%m-%dT%H:%MZ)"
  echo "server: $(docker run --rm $IMG_NGINX nginx -V 2>&1 | grep -E 'nginx version|built with|running with' | tr '\n' ' ')"
  echo "check client: $(docker run --rm $IMG_NGINX openssl version) ; $(docker run --rm $IMG_NGINX curl --version | head -1)"
  echo "older clients: $(docker run --rm --entrypoint openssl $IMG_U2404 version) (Ubuntu 24.04) ; $(docker run --rm --entrypoint openssl $IMG_U2204 version) (Ubuntu 22.04)"
  echo "classical server: $(docker run --rm --entrypoint nginx $IMG_U2404 -v 2>&1) with $(docker run --rm --entrypoint openssl $IMG_U2404 version)"
  echo "timing client: $(docker run --rm $IMG_PY python3 -c 'import ssl,sys; print("Python", sys.version.split()[0], ssl.OPENSSL_VERSION)')"
  echo "browser: $(grep -m1 -o 'Chromium [0-9.]*' out/browser.csv) via Playwright 1.65.2"
  echo "server TCP: $(cat out/server_tcp.txt)"
  echo "host: $(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | sed 's/^ //'), $(nproc) CPUs, kernel $(uname -r), Docker $(docker version -f '{{.Server.Version}}')"
  for i in $IMG_NGINX $IMG_PY $IMG_PW $IMG_U2404 $IMG_U2204; do
    echo "image $i: $(docker image inspect -f '{{if .RepoDigests}}{{index .RepoDigests 0}}{{else}}{{.Id}} (built locally){{end}}' $i)"; done
} > out/versions.txt
cat out/versions.txt
echo "end: $(date -u +%H:%M:%SZ)"
