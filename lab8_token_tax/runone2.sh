#!/bin/bash
# One Phase A run: a fresh h2srv (header table <table>), one client making <n> calls with one token, both logs kept.
# Usage: runone.sh <outdir> <client> <token label> <n> <seq|par> <table>
set -u; cd "$(dirname "$0")"
OUT=$1; C=$2; T=$3; N=$4; MODE=$5; TABLE=$6
mkdir -p out/$OUT
NAME=$C-$T-$MODE-t$TABLE
TF=${TOKDIR:-/lab/tokens}/$T.jwt; [ "$T" = none ] && TF=none
docker rm -f ${SRV_CT:-l8-h2} >/dev/null 2>&1
docker run -d --name ${SRV_CT:-l8-h2} --net lab8 --ip ${SRV_IP:-172.29.28.10} -v $PWD/tools:/t:ro -v $PWD/certs:/certs:ro -v $PWD/out:/out \
  alpine:3.22 /t/lab8 h2srv -addr :443 -table $TABLE -log /out/$OUT/$NAME.jsonl >/dev/null
sleep 0.7
URL=https://${SRV_NAME:-h2.lab8.test}/api/
case $C in
  chromium|firefox|webkit) docker exec -w /lab/browse l8-client node browse8.js $C https://${SRV_NAME:-h2.lab8.test}/ $TF $N $MODE $T ;;
  node) docker exec l8-client node /lab/clients/node8.js $URL $TF $N $MODE $T ;;
  go) docker exec l8-client /lab/tools/lab8 get -url $URL -token $TF -n $N -label $T $([ $MODE = par ] && echo -parallel) ;;
  curl) docker run --rm --network container:l8-client -v $PWD:/lab:ro -v $PWD/certs:/certs:ro --entrypoint sh \
          curlimages/curl:latest /lab/clients/curl8.sh $URL $TF $N $MODE $T ;;
  java) docker run --rm --network container:l8-client -v $PWD:/lab:ro -v $PWD/certs:/certs:ro \
          mcr.microsoft.com/openjdk/jdk:25-ubuntu java /lab/clients/Client.java $URL $TF $N $MODE $T ;;
esac > out/$OUT/$NAME.client.json 2> out/$OUT/$NAME.client.err
sleep 0.3
docker rm -f ${SRV_CT:-l8-h2} >/dev/null 2>&1
echo "$NAME $(head -c 300 out/$OUT/$NAME.client.json) $(head -c 200 out/$OUT/$NAME.client.err)"
