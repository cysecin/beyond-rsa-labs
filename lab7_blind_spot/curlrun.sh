#!/bin/sh
# curl (OpenSSL 3.5) fetches: one JSON line per fetch. Usage: curlrun.sh <on|off> <reps> <control ip> <port> [proxy] -- <names...>
PQ=$1; REPS=$2; IP=$3; PORT=$4; PROXY=$5; shift 5; [ "$1" = "--" ] && shift
CURVES=""; [ "$PQ" = off ] && CURVES="--curves X25519:P-256:P-384"
for n in "$@"; do i=0; while [ $i -lt $REPS ]; do i=$((i+1))
  host=$n.lab.test
  if [ -n "$PROXY" ]; then route="-x $PROXY"; else route="--resolve $host:$PORT:$IP"; fi
  started=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  out=$(curl -sS -m ${CURL_MAX:-8} --cacert /certs/ca.crt $CURVES $route -w '\n@@%{local_port} %{time_total} %{http_code}' https://$host:$PORT/ 2>/tmp/err)
  meta=$(printf '%s' "$out" | sed -n 's/^@@//p'); body=$(printf '%s' "$out" | grep -v '^@@' | head -1)
  set -- $meta "$@"; lp=$1; tt=$2; code=$3; shift 3
  err=$(head -c 150 /tmp/err | tr '"\\\n' "'/ ")
  ok=false; case "$body" in upstream*) [ "$code" = 200 ] && ok=true;; esac
  printf '{"client":"curl","pq":"%s","url":"https://%s:%s/","proxy":"%s","rep":%d,"ok":%s,"answer":"%s","err":"%s","local_port":%s,"ms":%s,"started":"%s"}\n' \
    "$PQ" "$host" "$PORT" "$PROXY" $i $ok "$body" "$err" "${lp:-0}" "$(awk -v t=${tt:-0} 'BEGIN{printf "%.1f", t*1000}')" "$started"
  sleep 0.1
done; done
