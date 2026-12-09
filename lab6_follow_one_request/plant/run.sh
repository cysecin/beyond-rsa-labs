#!/bin/bash
# Lab 6, plant (OT) path: start the plant, tap every segment, run one polling session (SCADA master, sensor) and the
# operator's browser, use remote access, then save captures, logs and versions.
# Usage: bash run.sh <stock|settings|wrap>   (settings/wrap add compose.<run>.yml and run-<run>.env)
set -uo pipefail
cd "$(dirname "$0")"; W=$PWD; RUN=${1:?run name}; OUT=$W/out/$RUN
log(){ echo "[$(date -u +%H:%M:%S)] $*"; }
F=(-f compose.yml); [ -f compose.$RUN.yml ] && F+=(-f compose.$RUN.yml)
PROPOSALS=default; [ -f run-$RUN.env ] && . ./run-$RUN.env
docker rm -f ot-capture >/dev/null 2>&1; docker compose "${F[@]}" down -v --remove-orphans >/dev/null 2>&1
rm -rf "$OUT"; mkdir -p "$OUT/logs"; rm -rf out/current; ln -s "$OUT" out/current
sed "s/PROPOSALS/$PROPOSALS/" conf/strongswan/plant.conf > "$OUT/swanctl-plant.conf"
sed "s/PROPOSALS/$PROPOSALS/" conf/strongswan/engineer.conf > "$OUT/swanctl-engineer.conf"

log "$RUN: create networks and containers"
docker compose "${F[@]}" up --no-start >"$OUT/logs/compose-create.log" 2>&1 || { log "create failed"; tail -5 "$OUT/logs/compose-create.log"; exit 1; }
docker run -d --name ot-capture --net host --cap-add NET_ADMIN --cap-add NET_RAW -v "$OUT:/cap" nicolaka/netshoot:latest \
  sh -c 'for i in otfield otctrl otops otwan; do tcpdump -i $i -s 0 -U -w /cap/$i.pcap 2>/cap/logs/tcpdump-$i.log & done; wait' >/dev/null
sleep 3
log "$RUN: start the plant"
T0=$(date +%s)
docker compose "${F[@]}" up -d >"$OUT/logs/compose-up.log" 2>&1 || { log "start failed"; tail -5 "$OUT/logs/compose-up.log"; }

wait_log(){ # container, pattern, timeout seconds (grep without -q so docker logs never dies of SIGPIPE)
  local t=0; until docker logs "$1" 2>&1 | grep -E "$2" >/dev/null; do sleep 3; t=$((t+3)); [ $t -ge ${3:-240} ] && { log "timeout waiting for $1"; return 1; }; done; }
wait_log ot-plc "opcua server up" 120
wait_log ot-rtu "rtu up" 60
wait_log ot-relay "relay up" 60
wait_log ot-collector "historian connected" 240
wait_log ot-collector "broker connected" 120
wait_log ot-grafana "HTTP Server Listen" 180
wait_log ot-nodered "Started flows" 180
sleep 5
log "$RUN: ready after $(( $(date +%s) - T0 )) s; polling session (${POLL_SECONDS:-45} s) and sensor"
docker exec -e POLL_SECONDS=${POLL_SECONDS:-45} ot-sensor python -u /apps/sensor.py > "$OUT/sensor.json" 2>"$OUT/logs/sensor.err" &
SP=$!
docker exec -e POLL_SECONDS=${POLL_SECONDS:-45} ot-scada python -u /apps/scada.py > "$OUT/scada.json" 2>"$OUT/logs/scada.err"
wait $SP
log "  scada: $(head -c 600 "$OUT/scada.json")"
log "  sensor: $(head -c 200 "$OUT/sensor.json")"
docker exec ot-operator node operator.js > "$OUT/operator.json" 2>"$OUT/logs/operator.err"; log "  operator: $(head -c 300 "$OUT/operator.json")"
# The cloud VM's kernel has no ESP, so only the IKE SA is built: its key exchange is what protects the tunnel.
docker exec ot-engineer-ipsec swanctl --initiate --ike site > "$OUT/ipsec.txt" 2>&1; docker exec ot-engineer-ipsec swanctl --list-sas >> "$OUT/ipsec.txt" 2>&1
log "  ipsec: $(grep -E 'selected proposal|established between|failed' "$OUT/ipsec.txt" | head -3 | tr '\n' ' ')"
docker exec ot-wg-engineer ping -c 3 -W 2 10.99.0.1 > "$OUT/wireguard.txt" 2>&1; log "  wireguard: $(grep -E 'packets' "$OUT/wireguard.txt")"
PSK=false; docker exec ot-wg-plant wg show wg0 2>/dev/null | grep -q "preshared key" && PSK=true
echo "{\"wireguard_psk\": $PSK}" > "$OUT/run-notes.json"; log "  wireguard pre-shared key set: $PSK"
docker exec ot-engineer-ssh ssh -i /keys/admin_ed25519 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -p 2222 \
  engineer@ews.wan.plant.test 'uname -sr' > "$OUT/engineer-ssh.txt" 2>&1; log "  engineer ssh: $(tr '\n' ' ' < "$OUT/engineer-ssh.txt" | head -c 160)"
docker exec ot-historian psql -U postgres -d plant -Atc "SELECT topic, count(*) FROM readings GROUP BY 1 ORDER BY 1" > "$OUT/historian.txt" 2>&1
log "  historian: $(tr '\n' ' ' < "$OUT/historian.txt")"
sleep 10

log "$RUN: versions, addresses and logs"
for n in field control ops wan; do docker network inspect plant_$n; done > "$OUT/networks.json"
for c in $(docker ps -a --filter name=ot- --format '{{.Names}}' | grep -v ot-capture); do docker logs "$c" > "$OUT/logs/$c.log" 2>&1; done
bash ./versions.sh > "$OUT/versions.txt" 2>&1
docker stop ot-capture >/dev/null; docker rm ot-capture >/dev/null
docker compose "${F[@]}" down -v >"$OUT/logs/compose-down.log" 2>&1
log "$RUN: done; captures: $(ls "$OUT"/*.pcap | wc -l) files, $(du -sh "$OUT" | cut -f1)"
