#!/bin/bash
# Lab 12 re-run (6 Dec 2026), part 2: what TURN over TLS costs a call when packets drop.
# Same setup as turn12.sh (coturn, Chromium and Firefox 159 from Playwright 1.65.2, relay candidates only), but each
# call holds for HOLD seconds: the tone plays out of an audio element on each side (so the jitter buffer runs), and both
# ends send a numbered, time-stamped message (about 140 bytes) every 20 ms on an unordered data channel that never resends
# (like audio packets); both browsers share the machine's clock, so arrival time minus stamp is the one-way delay.
# Then each side reads its own audio receive stats. Four runs, three calls per pair each:
#   Z-tls, Z-udp   TURN over TLS / over UDP, no added loss
#   L-tls, L-udp   the same with 10% of packets from the TURN server dropped at random on arrival in the browsers'
#                  container (iptables statistic, like the 5 Dec loss test; dropping on arrival is silent, like real loss)
# Over UDP a lost packet is gone and the browser conceals it; over TLS, TCP sends it again and the audio behind it waits.
# Usage: bash turn12_loss.sh   Output: logs/{Z,L}-*.jsonl, logs/loss-counters.txt, out/loss_summary.md
set -eu
cd "$(dirname "$0")"; L=$PWD
IMG_PW=mcr.microsoft.com/playwright:v1.65.2-noble
IMG_TURN=mirror.gcr.io/coturn/coturn:latest
IMG_NS=nicolaka/netshoot:latest
TRIALS=${TRIALS:-3}; HOLD=${HOLD:-15}; LOSS=${LOSS:-10}
USER_=lab; PASS=lab12-turn-test          # throwaway TURN credentials for this lab only
clean() { docker rm -f l12-pw l12-turn >/dev/null 2>&1 || true; docker network rm lab12 >/dev/null 2>&1 || true; }
clean; trap clean EXIT
mkdir -p logs out work; rm -f logs/Z-*.jsonl logs/L-*.jsonl logs/loss-counters.txt
echo "start: $(date -u +%H:%M:%SZ)"
docker network create --subnet 172.29.12.0/24 -o com.docker.network.bridge.name=l12br lab12 >/dev/null
docker run -d --name l12-turn --network lab12 --ip 172.29.12.20 -v "$L/certs:/certs:ro" $IMG_TURN \
  -n --log-file=stdout --no-cli --fingerprint --lt-cred-mech --realm=lab12.test --user=$USER_:$PASS \
  --listening-ip=172.29.12.20 --relay-ip=172.29.12.20 --cert=/certs/turn.crt --pkey=/certs/turn.key \
  --min-port=49160 --max-port=49260 >/dev/null
docker run -d --name l12-pw --network lab12 --ip 172.29.12.10 --add-host turn.lab12.test:172.29.12.20 --shm-size 1g \
  -v "$L:/lab" $IMG_PW sleep infinity >/dev/null
sleep 3
nt() { docker run --rm --net container:l12-pw --cap-add NET_ADMIN --cap-add NET_RAW $IMG_NS sh -c "$1"; }
call() { # label, extra env...
  local label=$1; shift
  echo "[$(date -u +%H:%M:%S)] $label"
  docker exec -w /lab/node -e LABEL=$label -e TRIALS=$TRIALS -e HOLD=$HOLD -e TURN_USER=$USER_ -e TURN_PASS=$PASS \
    -e CHROMIUM_ARGS=--ignore-certificate-errors "$@" l12-pw timeout 1800 node calls12.js 2>&1 | tee -a logs/calls-loss.log
  nt "iptables -L INPUT -v -n -x" | awk -v l=$label '/172.29.12.20/ {$1=$1; print l": "$0}' | tee -a logs/loss-counters.txt
}
TLS='turns:turn.lab12.test:5349?transport=tcp'; UDP='turn:172.29.12.20:3478?transport=udp'
for loss in 0 $LOSS; do
  p=$(python3 -c "print($loss/100)"); tag=Z; [ $loss -gt 0 ] && tag=L
  nt "iptables -F INPUT; iptables -A INPUT -i eth0 -s 172.29.12.20; if [ $loss -gt 0 ]; then iptables -A INPUT -i eth0 -s 172.29.12.20 -m statistic --mode random --probability $p -j DROP; fi; iptables -S INPUT"
  call $tag-tls -e TURN="$TLS" -e PAIRS='chromium>chromium,firefox>firefox'
  call $tag-udp -e TURN="$UDP" -e PAIRS='chromium>chromium,firefox>firefox'
done
nt "iptables -F INPUT"
echo "end: $(date -u +%H:%M:%SZ)"
