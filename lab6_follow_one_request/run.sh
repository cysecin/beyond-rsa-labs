#!/bin/bash
# Lab 6 run: start the reference bank, tap every segment, walk the journeys, save captures, logs and versions.
# Usage: bash run.sh <stock|settings|upgrades>   (settings/upgrades add compose.<run>.yml and run-<run>.env)
set -uo pipefail
cd "$(dirname "$0")"; W=$PWD; RUN=${1:?run name}; OUT=$W/out/$RUN
log(){ echo "[$(date -u +%H:%M:%S)] $*"; }
F=(-f compose.yml); [ -f compose.$RUN.yml ] && F+=(-f compose.$RUN.yml)
PROPOSALS=default; [ -f run-$RUN.env ] && . ./run-$RUN.env
docker rm -f l6-capture >/dev/null 2>&1; docker compose "${F[@]}" down -v --remove-orphans >/dev/null 2>&1
rm -rf "$OUT"; mkdir -p "$OUT/logs"; rm -rf out/current; ln -s "$OUT" out/current
sed "s/PROPOSALS/$PROPOSALS/" conf/strongswan/hq.conf > "$OUT/swanctl-hq.conf"
sed "s/PROPOSALS/$PROPOSALS/" conf/strongswan/branch.conf > "$OUT/swanctl-branch.conf"
[ -x ./prepare-$RUN.sh ] && ./prepare-$RUN.sh "$OUT"

log "$RUN: create networks and containers"
docker compose "${F[@]}" up --no-start >"$OUT/logs/compose-create.log" 2>&1 || { log "create failed"; exit 1; }
docker run -d --name l6-capture --net host --cap-add NET_ADMIN --cap-add NET_RAW -v "$OUT:/cap" nicolaka/netshoot:latest \
  sh -c 'for i in l6inet l6edge l6inside l6data l6wan; do tcpdump -i $i -s 0 -U -w /cap/$i.pcap 2>/cap/logs/tcpdump-$i.log & done; wait' >/dev/null
sleep 3
log "$RUN: start the bank"
T0=$(date +%s)
docker compose "${F[@]}" up -d >"$OUT/logs/compose-up.log" 2>&1 || { log "start failed"; tail -5 "$OUT/logs/compose-up.log"; }

wait_log(){ # container, pattern, timeout seconds
  # grep without -q reads the whole log, so docker logs never dies of SIGPIPE (which pipefail would count as a miss)
  local t=0; until docker logs "$1" 2>&1 | grep -E "$2" >/dev/null; do sleep 3; t=$((t+3)); [ $t -ge ${3:-300} ] && { log "timeout waiting for $1"; return 1; }; done; }
wait_log l6-keycloak "Keycloak .* started" 420
wait_log l6-accounts "accounts listening" 120
wait_log l6-payments "payments listening" 120
wait_log l6-kafka "Kafka Server started|Transitioning from RECOVERY to RUNNING|Kafka startTimeMs" 240
wait_log l6-rabbitmq "Server startup complete" 240
wait_log l6-pg-dr "database system is ready to accept read-only connections" 300
sleep 10
log "$RUN: ready after $(( $(date +%s) - T0 )) s; walking the journeys"
for b in chromium firefox webkit; do
  docker exec l6-visitor-$b node journeys.js > "$OUT/journey-$b.json" 2>"$OUT/logs/journey-$b.err"; log "  $b: $(head -c 300 "$OUT/journey-$b.json")"
done
docker exec l6-partner-api curl -sS --cacert /certs/ca.crt -X POST https://api.bank.test/api/payments -d 'to=Partner+Co&amount=10.00' > "$OUT/partner-api.txt" 2>&1
log "  partner API: $(head -c 120 "$OUT/partner-api.txt")"
sleep 8
docker exec l6-reporting dotnet /app/Reporting.dll > "$OUT/reporting.txt" 2>&1; log "  reporting: $(tr '\n' ' ' < "$OUT/reporting.txt" | head -c 300)"
docker exec l6-admin-laptop ssh -i /keys/admin_ed25519 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -p 2222 bank@core.wan.bank.test 'ls -1' > "$OUT/admin-ssh.txt" 2>&1
log "  admin ssh: $(tr '\n' ' ' < "$OUT/admin-ssh.txt" | head -c 200)"
# The cloud VM's kernel has no ESP (CONFIG_INET_ESP unset), so only the IKE SA is built: its key exchange is what
# protects the tunnel (the ESP keys are derived from it), and it is what the capture measures.
docker exec l6-gw-hq swanctl --initiate --ike site > "$OUT/ipsec.txt" 2>&1; docker exec l6-gw-hq swanctl --list-sas >> "$OUT/ipsec.txt" 2>&1
log "  ipsec: $(grep -E 'selected proposal|established between|failed' "$OUT/ipsec.txt" | head -3 | tr '\n' ' ')"
docker exec l6-wg-laptop ping -c 3 -W 2 10.99.0.1 > "$OUT/wireguard.txt" 2>&1; log "  wireguard: $(grep -E 'packets' "$OUT/wireguard.txt")"
# A WireGuard pre-shared key never shows on the wire, so record from the tunnel itself whether one is set
PSK=false; docker exec l6-wg-hq wg show wg0 2>/dev/null | grep -q "preshared key" && PSK=true
echo "{\"wireguard_psk\": $PSK}" > "$OUT/run-notes.json"; log "  wireguard pre-shared key set: $PSK"
sleep 15

log "$RUN: versions, addresses and logs"
for n in internet edge inside data wan; do docker network inspect lab6_$n; done > "$OUT/networks.json"
for c in $(docker ps -a --filter name=l6- --format '{{.Names}}' | grep -v l6-capture); do docker logs "$c" > "$OUT/logs/$c.log" 2>&1; done
bash ./versions.sh > "$OUT/versions.txt" 2>&1
docker stop l6-capture >/dev/null; docker rm l6-capture >/dev/null
docker compose "${F[@]}" down -v >"$OUT/logs/compose-down.log" 2>&1
log "$RUN: done; captures: $(ls "$OUT"/*.pcap | wc -l) files, $(du -sh "$OUT" | cut -f1)"
