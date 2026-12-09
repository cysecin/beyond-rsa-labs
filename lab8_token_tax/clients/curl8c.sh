#!/bin/sh
# Lab 8 Phase C curl client: 101 calls in one curl run, so they share one HTTP/2 connection; the first call opens it.
# The 100 timed calls: one after another (seq) = from the end of the first call to the end of the last; all at once
# (par, -Z) = from the moment the connection was ready to the end of the last. Times from curl's own clock (%time).
# Usage: curl8c.sh <base url ending in /> <token file|none> <seq|par> <label>
BASE=$1; TOKF=$2; MODE=$3; LABEL=$4
set -- -s --http2 --cacert /certs/ca.crt -o /dev/null -w '%{url} %time{%s.%f} %{time_appconnect} %{time_total} %{http_code}\n'
[ "$TOKF" != none ] && set -- "$@" -H "Authorization: Bearer $(cat "$TOKF")"
[ "$MODE" = par ] && set -- "$@" -Z --parallel-max 101
V=$(curl --version | head -1 | cut -d' ' -f2)
curl "$@" "${BASE}[0-100]" | awk -v mode="$MODE" -v label="$LABEL" -v v="$V" '
  { n = split($1, p, "/"); i = p[n]; done[i] = $2; app[i] = $3; tot[i] = $4; code[$5]++; if ($2 > last) last = $2 }
  END {
    if (mode == "seq") start = done[0]; else start = done[0] - tot[0] + app[0];
    c = ""; for (k in code) c = c (c == "" ? "" : ",") "\"" k "\":" code[k];
    printf "{\"client\":\"curl\",\"version\":\"%s\",\"token\":\"%s\",\"n\":100,\"mode\":\"%s\",\"codes\":{%s},\"ms\":%.1f,\"first_call_untimed\":true}\n", v, label, mode, c, (last - start) * 1000
  }'
