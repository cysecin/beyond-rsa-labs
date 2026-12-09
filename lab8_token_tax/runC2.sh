#!/bin/bash
# Phase C2: the same slow-uplink timing as Phase C for the other two browser engines, Firefox and WebKit (the engine
# under Safari), against the default 4,096-byte table only (Phase A2: a bigger table changes nothing for them, since
# both never index the Authorization header). Three rounds, one after another and all at once.
cd "$(dirname "$0")"
OUT=${OUT:-out/C}; mkdir -p $OUT; D=${OUT#out/}
RATE=${RATE:-750}; DELAY=${DELAY:-150ms}
start() {
  docker rm -f l8-h2 l8-shaper >/dev/null 2>&1
  docker run -d --name l8-h2 --net lab8 --ip 172.29.28.10 -v $PWD/tools:/t:ro -v $PWD/certs:/certs:ro -v $PWD/out:/out \
    alpine:3.22 /t/lab8 h2srv -addr :443 -table $1 -log /out/$D/$2.jsonl >/dev/null
  docker run -d --name l8-shaper --network container:l8-h2 --cap-add NET_ADMIN -v $PWD/tools:/t:ro -v $PWD/out:/out \
    nicolaka/netshoot sh -c "iptables -A INPUT -s 172.29.28.30 -p tcp --dport 443 -j NFQUEUE --queue-num 8; exec /t/lab8 shaper -queue 8 -rate $RATE -delay $DELAY 2>/out/$D/$2.shaper.log" >/dev/null
  sleep 1
}
run() { # browser token mode table round
  C=$1; T=$2; M=$3; TB=$4; R=$5; NAME=$C-$T-$M-t$TB-r$R
  TF=/lab/tokens/$T.jwt; [ $T = none ] && TF=none
  start $TB $NAME
  docker exec -w /lab/browse l8-client node browse8.js $C https://h2.lab8.test/ $TF 100 $M $T > $OUT/$NAME.client.json 2> $OUT/$NAME.client.err
  docker rm -f l8-h2 l8-shaper >/dev/null 2>&1
  echo "$NAME $(head -c 250 $OUT/$NAME.client.json)"
}
for R in ${ROUNDS:-1 2 3}; do
  for M in ${MODES:-seq par}; do
    for T in ${TOKENS:-none ES256 ML-DSA-44 ML-DSA-65 ML-DSA-87}; do
      run firefox $T $M 4096 $R; run webkit $T $M 4096 $R
    done
  done
done
echo PHASE_C2_DONE
