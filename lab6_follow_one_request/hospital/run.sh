#!/bin/bash
# Lab 6, hospital path: start the hospital, tap every segment, run one clinical session (a CT series goes to the PACS
# and on to the teleradiology reader, the analyzer sends three lab results through Mirth, the clinician signs in and
# watches the patient page, a partner pulls the record across the WAN), then save captures, logs and versions.
# Usage: bash run.sh <stock|settings|upgrades>   (settings/upgrades add compose.<run>.yml)
set -uo pipefail
cd "$(dirname "$0")"; W=$PWD; RUN=${1:?run name}; OUT=$W/out/$RUN
SESSION=${SESSION_SECONDS:-45}
log(){ echo "[$(date -u +%H:%M:%S)] $*"; }
F=(-f compose.yml); [ "$RUN" != stock ] && F+=(-f compose.settings.yml); [ "$RUN" = upgrades ] && F+=(-f compose.upgrades.yml)
docker rm -f hp-capture >/dev/null 2>&1; docker compose "${F[@]}" down -v --remove-orphans >/dev/null 2>&1
rm -rf "$OUT"; mkdir -p "$OUT/logs"; rm -f out/current; ln -s "$OUT" out/current

log "$RUN: create networks and containers"
docker compose "${F[@]}" up --no-start >"$OUT/logs/compose-create.log" 2>&1 || { log "create failed"; tail -5 "$OUT/logs/compose-create.log"; exit 1; }
docker run -d --name hp-capture --net host --cap-add NET_ADMIN --cap-add NET_RAW -v "$OUT:/cap" nicolaka/netshoot:latest \
  sh -c 'for i in hpclin hpapps hpdata hpdev hpwan; do tcpdump -i $i -s 0 -U -w /cap/$i.pcap 2>/cap/logs/tcpdump-$i.log & done; wait' >/dev/null
sleep 3
log "$RUN: start the hospital"
T0=$(date +%s)
docker compose "${F[@]}" up -d >"$OUT/logs/compose-up.log" 2>&1 || { log "start failed"; tail -5 "$OUT/logs/compose-up.log"; }

wait_log(){ # container, pattern, timeout seconds (grep without -q so docker logs never dies of SIGPIPE)
  local t=0; until docker logs "$1" 2>&1 | grep -E "$2" >/dev/null; do sleep 3; t=$((t+3)); [ $t -ge ${3:-240} ] && { log "timeout waiting for $1"; return 1; }; done; }
wait_log hp-sql "SQL Server is now ready for client connections" 180
wait_log hp-dr-db "dr copy done" 240
wait_log hp-keycloak "Listening on: .*https" 240
wait_log hp-pacs "Orthanc has started" 120
wait_log hp-telerad "Orthanc has started" 120
wait_log hp-mirth "Web server running at" 240
wait_log hp-hapi "Started Application" 360
wait_log hp-fhir "Now listening on|Application started" 360
wait_log hp-portal "records seeded" 360

# Load the channel through Mirth's own REST API from inside its container (localhost: not on any captured segment).
MAPI(){ docker exec hp-mirth curl -sk -b /tmp/mc -c /tmp/mc -H 'X-Requested-With: OpenAPI' "$@"; }
MAPI -o /dev/null -d 'username=admin&password=admin' https://localhost:8443/api/users/_login
MAPI -o /dev/null -w '%{http_code}' -H 'Content-Type: application/xml' --data-binary @/conf-mirth/channel.xml \
  'https://localhost:8443/api/channels?override=true' > "$OUT/logs/mirth-setup.log"
MAPI -o /dev/null -w ' %{http_code}' -X POST 'https://localhost:8443/api/channels/6c1b0e5a-1ab6-4c4e-9a59-0000000000a6/_deploy?returnErrors=true' >> "$OUT/logs/mirth-setup.log"
t=0; until MAPI 'https://localhost:8443/api/channels/6c1b0e5a-1ab6-4c4e-9a59-0000000000a6/status' | grep -q STARTED; do
  sleep 2; t=$((t+2)); [ $t -ge 60 ] && { log "mirth channel not started"; break; }; done
sleep 3
log "$RUN: ready after $(( $(date +%s) - T0 )) s (mirth setup http: $(cat "$OUT/logs/mirth-setup.log")); clinical session (${SESSION} s)"

docker exec hp-modality python -u /apps/devices/modality.py > "$OUT/modality.json" 2>"$OUT/logs/modality.err"
log "  modality: $(head -c 300 "$OUT/modality.json")"
docker exec -e SESSION_SECONDS=$SESSION hp-analyzer python -u /apps/devices/analyzer.py > "$OUT/analyzer.json" 2>"$OUT/logs/analyzer.err" &
AP=$!
docker exec -e SESSION_SECONDS=$SESSION hp-clinician node clinician.js > "$OUT/clinician.json" 2>"$OUT/logs/clinician.err"
wait $AP
log "  analyzer: $(head -c 300 "$OUT/analyzer.json")"
log "  clinician: $(head -c 700 "$OUT/clinician.json")"
docker exec hp-partner python -u /apps/devices/partner.py > "$OUT/partner.json" 2>"$OUT/logs/partner.err"
log "  partner: $(head -c 300 "$OUT/partner.json")"
sleep 5
# The reader's own count of stored images, from its REST API on localhost
docker exec hp-telerad wget -qO- http://127.0.0.1:8042/statistics | grep -o '"CountInstances" : [0-9]*' > "$OUT/telerad.txt" 2>&1
log "  telerad: $(cat "$OUT/telerad.txt")"
MAPI 'https://localhost:8443/api/channels/6c1b0e5a-1ab6-4c4e-9a59-0000000000a6/statistics' > "$OUT/mirth-stats.xml" 2>&1
log "  mirth: $(grep -o -E '<(received|sent|error)>[0-9]+' "$OUT/mirth-stats.xml" | tr '\n' ' ')"
docker exec hp-hapi-db psql -U postgres -Atc "SELECT application_name, state, sync_state FROM pg_stat_replication" > "$OUT/replication.txt" 2>&1
log "  dr copy: $(tr '\n' ' ' < "$OUT/replication.txt")"
sleep 5

log "$RUN: versions, addresses and logs"
for n in clinic apps data devices wan; do docker network inspect hospital_$n; done > "$OUT/networks.json"
for c in $(docker ps -a --filter name=hp- --format '{{.Names}}' | grep -v hp-capture); do docker logs "$c" > "$OUT/logs/$c.log" 2>&1; done
docker stop hp-capture >/dev/null; docker rm hp-capture >/dev/null
bash ./versions.sh > "$OUT/versions.txt" 2>&1   # after the capture: it asks the FHIR servers for their versions
docker compose "${F[@]}" down -v >"$OUT/logs/compose-down.log" 2>&1
log "$RUN: done; captures: $(ls "$OUT"/*.pcap | wc -l) files, $(du -sh "$OUT" | cut -f1)"
