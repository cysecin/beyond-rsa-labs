#!/bin/bash
# One Phase B wire run: capture the client's traffic to one server while Chromium loads the page and makes 100 calls
# over HTTP/2 or HTTP/3, then count the payload bytes each way. Usage: wire.sh <server> <h2|h3> <token> [outdir]
cd "$(dirname "$0")"
S=$1; P=$2; T=$3; OUT=${4:-B/wire}
IP=$(docker exec l8-client getent hosts $S.lab8.test | cut -d' ' -f1)
NAME=$S-$P-$T
TF=/lab/tokens/$T.jwt; [ "$T" = none ] && TF=none
mkdir -p out/$OUT
docker rm -f l8-cap >/dev/null 2>&1
docker run -d --name l8-cap --network container:l8-client -v $PWD/out:/out nicolaka/netshoot \
  tcpdump -i eth0 -U -s 200 -w /out/$OUT/$NAME.pcap host $IP >/dev/null
sleep 1
if [ $P = h3 ]; then ARGS="--enable-quic --origin-to-force-quic-on=$S.lab8.test:443 --ignore-certificate-errors-spki-list=oYsz4HiaGCYWNESCwyAUkIqYeg3lPsiS6bJxaaJppzc="; else ARGS="--disable-quic"; fi
docker exec -w /lab/browse l8-client node browse8.js chromium https://$S.lab8.test/ $TF 100 seq $T $ARGS > out/$OUT/$NAME.client.json 2>out/$OUT/$NAME.client.err
sleep 1
docker stop -t 2 l8-cap >/dev/null; docker rm l8-cap >/dev/null
B=$(python3 analysis/pcapbytes.py out/$OUT/$NAME.pcap 172.29.28.30 $IP)
echo "{\"server\":\"$S\",\"proto\":\"$P\",\"token\":\"$T\",\"wire\":$B,\"client\":$(cat out/$OUT/$NAME.client.json || echo null)}" | tee -a out/$OUT/wire.jsonl
