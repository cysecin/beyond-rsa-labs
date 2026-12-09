#!/bin/bash
# Phase C: seconds for 100 calls on an open connection over a slow mobile uplink (750 kbit/s and a 150 ms round
# trip, all of it on the way up: the upload side of Lighthouse's "Slow 4G" mobile profile), Chromium, curl and Go, one
# after another and all at once, with no token, ES256 and ML-DSA-44/65/87; Chromium also against a server that
# offers a 65,536-byte header table. Three rounds; the server (h2srv) logs every header block as in Phase A.
# The delay sits in the server's network namespace, on packets arriving from the client: held on the client's own
# stack, Linux's TCP Small Queues counts them as still queued and lets only about two packets out per round trip,
# which slowed big requests far below the link rate (a first run made that way was set aside, out/C-discarded).
cd "$(dirname "$0")"
OUT=${OUT:-out/C}; mkdir -p $OUT; D=${OUT#out/}
RATE=${RATE:-750}; DELAY=${DELAY:-150ms}
start() { # table name: the server, then the shaper in the server's namespace
  docker rm -f l8-h2 l8-shaper >/dev/null 2>&1
  docker run -d --name l8-h2 --net lab8 --ip 172.29.28.10 -v $PWD/tools:/t:ro -v $PWD/certs:/certs:ro -v $PWD/out:/out \
    alpine:3.22 /t/lab8 h2srv -addr :443 -table $1 -log /out/$D/$2.jsonl >/dev/null
  docker run -d --name l8-shaper --network container:l8-h2 --cap-add NET_ADMIN -v $PWD/tools:/t:ro -v $PWD/out:/out \
    nicolaka/netshoot sh -c "iptables -A INPUT -s 172.29.28.30 -p tcp --dport 443 -j NFQUEUE --queue-num 8; exec /t/lab8 shaper -queue 8 -rate $RATE -delay $DELAY 2>/out/$D/$2.shaper.log" >/dev/null
  sleep 1
}
run() { # client token mode table round
  C=$1; T=$2; M=$3; TB=$4; R=$5; NAME=$C-$T-$M-t$TB-r$R
  TF=/lab/tokens/$T.jwt; [ $T = none ] && TF=none
  start $TB $NAME
  case $C in
    chromium) docker exec -w /lab/browse l8-client node browse8.js chromium https://h2.lab8.test/ $TF 100 $M $T --disable-quic ;;
    go) docker exec l8-client /lab/tools/lab8 get -url https://h2.lab8.test/api/ -token $TF -n 101 -warm -label $T $([ $M = par ] && echo -parallel) ;;
    curl) docker run --rm --network container:l8-client -v $PWD:/lab:ro -v $PWD/certs:/certs:ro --entrypoint sh \
            curlimages/curl:latest /lab/clients/curl8c.sh https://h2.lab8.test/api/ $TF $M $T ;;
  esac > $OUT/$NAME.client.json 2> $OUT/$NAME.client.err
  docker rm -f l8-h2 l8-shaper >/dev/null 2>&1
  echo "$NAME $(head -c 250 $OUT/$NAME.client.json)"
}
for R in ${ROUNDS:-1 2 3}; do
  for M in ${MODES:-seq par}; do
    for T in ${TOKENS:-none ES256 ML-DSA-44 ML-DSA-65 ML-DSA-87}; do
      run chromium $T $M 4096 $R; run curl $T $M 4096 $R; run go $T $M 4096 $R; run chromium $T $M 65536 $R
    done
  done
done
echo PHASE_C_DONE
