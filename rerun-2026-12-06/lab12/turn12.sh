#!/bin/bash
# Lab 12 re-run (6 Dec 2026): browser calls relayed through a TURN server, which the 5 Dec run did not do (it only
# probed coturn with openssl s_client). Both browsers may use only relay candidates (iceTransportPolicy "relay"), so
# every packet of the call crosses coturn. Two runs, TRIALS calls per pair each:
#   T-tls   TURN over TLS (turns:, TCP 5349): which key exchange protects the browser-to-TURN leg
#   T-udp   TURN over UDP (turn:, 3478): the call's own DTLS handshake, visible inside the TURN messages
# Browsers: Chromium 159 and Firefox 159 from Playwright 1.65.2. TURN: coturn (version in out/versions.txt) with the
# lab certificate (ECDSA P-256 key, lab CA; names turn.lab12.test and 172.29.12.20), long-term credentials, no config
# file. Capture on the lab bridge. Over TLS the browsers reach TURN by name (turn.lab12.test, an /etc/hosts entry):
# Firefox sends no TURN-over-TLS request to a bare IP address. Over UDP they use the IP address: Chromium sent no
# TURN-over-UDP request to the name (smoke tests, 6 Dec). Both accept the lab certificate without checking it: Chromium with
# --ignore-certificate-errors, Firefox with Playwright's ignoreHTTPSErrors in its own profile (see calls12.js). That
# changes no handshake message; without it Firefox ends the TLS handshake with an alert after the certificate.
# Usage: bash turn12.sh   Output: logs/, captures/, out/
set -eu
cd "$(dirname "$0")"; L=$PWD
IMG_PW=mcr.microsoft.com/playwright:v1.65.2-noble
IMG_TURN=mirror.gcr.io/coturn/coturn:latest
IMG_NS=nicolaka/netshoot:latest
TRIALS=${TRIALS:-3}
USER_=lab; PASS=lab12-turn-test          # throwaway TURN credentials for this lab only
clean() { docker rm -f l12-pw l12-turn l12-cap >/dev/null 2>&1 || true; docker network rm lab12 >/dev/null 2>&1 || true; }
clean; trap clean EXIT
rm -rf logs captures out work; mkdir -p logs captures out work
echo "start: $(date -u +%H:%M:%SZ)"
docker network create --subnet 172.29.12.0/24 -o com.docker.network.bridge.name=l12br lab12 >/dev/null
docker run -d --name l12-turn --network lab12 --ip 172.29.12.20 -v "$L/certs:/certs:ro" $IMG_TURN \
  -n --log-file=stdout --verbose --no-cli --fingerprint --lt-cred-mech --realm=lab12.test --user=$USER_:$PASS \
  --listening-ip=172.29.12.20 --relay-ip=172.29.12.20 --cert=/certs/turn.crt --pkey=/certs/turn.key \
  --min-port=49160 --max-port=49260 >/dev/null
docker run -d --name l12-cap --net host --cap-add NET_ADMIN --cap-add NET_RAW -v "$L/captures:/cap" $IMG_NS \
  sh -c 'tcpdump -i l12br -s 0 -U -w /cap/T.pcap host 172.29.12.20 2>/cap/tcpdump.log' >/dev/null
docker run -d --name l12-pw --network lab12 --ip 172.29.12.10 --add-host turn.lab12.test:172.29.12.20 --shm-size 1g -v "$L:/lab" $IMG_PW sleep infinity >/dev/null
sleep 3
docker logs l12-turn 2>&1 | grep -iE 'version|TLS 1|DTLS|listener opened on : 172' | head -20 > logs/turn-startup.txt || true
call() { # label, extra env...
  local label=$1; shift
  echo "[$(date -u +%H:%M:%S)] $label"
  docker exec -w /lab/node -e LABEL=$label -e TRIALS=$TRIALS -e TURN_USER=$USER_ -e TURN_PASS=$PASS \
    -e SSLKEYLOGFILE=/lab/work/keys-$label.txt -e CHROMIUM_ARGS=--ignore-certificate-errors "$@" l12-pw timeout 900 node calls12.js 2>&1 | tee -a logs/calls.log
}
call T-tls -e TURN='turns:turn.lab12.test:5349?transport=tcp' -e PAIRS='chromium>chromium,firefox>firefox,chromium>firefox,firefox>chromium'
call T-udp -e TURN='turn:172.29.12.20:3478?transport=udp' -e PAIRS='chromium>chromium,firefox>firefox,chromium>firefox,firefox>chromium'
sleep 2; docker stop l12-cap >/dev/null
docker logs l12-turn > logs/turn.log 2>&1
{
  echo "run at: $(date -u +%Y-%m-%dT%H:%MZ)"
  echo "coturn: $(docker run --rm --entrypoint turnserver $IMG_TURN --version 2>&1 | head -1) ; $(docker run --rm --entrypoint sh $IMG_TURN -c 'openssl version 2>/dev/null || true; . /etc/os-release; echo $PRETTY_NAME')"
  echo "browsers: $(grep -ho '"offererVersion":"[^"]*"' logs/T-*.jsonl | sort -u | tr '\n' ' ')"
  for i in $IMG_PW $IMG_TURN $IMG_NS; do echo "image $i: $(docker image inspect -f '{{index .RepoDigests 0}}' $i)"; done
  echo "host: $(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | sed 's/^ //'), $(nproc) CPUs, kernel $(uname -r)"
} | tee out/versions.txt
echo "end: $(date -u +%H:%M:%SZ)"
