#!/bin/sh
# Lab 8 curl client: N calls in one curl run, so they share one HTTP/2 connection (curl encodes headers with nghttp2),
# each with "Authorization: Bearer <token>" or no token, one after another (seq) or all at once (par, -Z).
# Usage: curl8.sh <base url ending in /> <token file|none> <n> <seq|par> <label> [extra curl flags]
BASE=$1; TOKF=$2; N=$3; MODE=$4; LABEL=$5; shift 5
set -- "$@" -s --http2 --cacert /certs/ca.crt -o /dev/null -w '%{http_code}\n'
[ "$TOKF" != none ] && set -- "$@" -H "Authorization: Bearer $(cat "$TOKF")"
[ "$MODE" = par ] && set -- "$@" -Z --parallel-max 100
T0=$(date +%s%N)
CODES=$(curl "$@" "${BASE}[0-$((N - 1))]" | sort | uniq -c | awk '{printf "%s\"%s\":%s", (NR>1?",":""), $2, $1}')
T1=$(date +%s%N)
V=$(curl --version | head -1 | cut -d' ' -f2)
echo "{\"client\":\"curl\",\"version\":\"$V\",\"token\":\"$LABEL\",\"n\":$N,\"mode\":\"$MODE\",\"codes\":{$CODES},\"ms\":$(( (T1 - T0) / 1000000 ))}"
