#!/bin/bash
# Phase D, gRPC. D1: how much token metadata each server takes (grpc-go and grpc-java servers, both clients, 1 to 6
# token-sized entries per call, 3 calls each). D2: header bytes per call from each client, 100 calls on one channel,
# logged exactly by h2srv (which answers gRPC) at its own address (h2b.lab8.test) so Phase C's shaping does not apply.
cd "$(dirname "$0")"
mkdir -p out/D
JAVA="docker run --rm --network container:l8-client -v $PWD/grpcjava/target:/g:ro -v $PWD/certs:/certs:ro -v $PWD/tokens:/tokens:ro mcr.microsoft.com/openjdk/jdk:25-ubuntu java -cp /g/classes:/g/lib/* Lab8Grpc client"
: > out/D/limits.jsonl
for S in grpc-go grpc-java; do
  for T in ES256 ML-DSA-44 ML-DSA-65 ML-DSA-87; do
    for K in 1 2 3 4 5 6; do
      docker exec l8-client /lab/tools/lab8 grpccli -addr $S.lab8.test:443 -sni $S.lab8.test -n 3 -token /lab/tokens/$T.jwt \
        -extra $((K - 1)) -label $T -server $S >> out/D/limits.jsonl
      $JAVA $S.lab8.test $S.lab8.test /tokens/$T.jwt 3 $((K - 1)) $T $S 2>/dev/null | grep '^{' >> out/D/limits.jsonl
    done
  done
done
for C in grpc-go grpc-java; do
  for T in none ES256 ML-DSA-44 ML-DSA-65 ML-DSA-87; do
    docker rm -f l8-h2b >/dev/null 2>&1
    docker run -d --name l8-h2b --net lab8 --ip 172.29.28.20 -v $PWD/tools:/t:ro -v $PWD/certs:/certs:ro -v $PWD/out:/out \
      alpine:3.22 /t/lab8 h2srv -addr :443 -table 4096 -log /out/D/$C-$T-seq-t4096.jsonl >/dev/null
    sleep 0.7
    TF=/lab/tokens/$T.jwt; [ $T = none ] && TF=none
    if [ $C = grpc-go ]; then
      docker exec l8-client /lab/tools/lab8 grpccli -addr h2b.lab8.test:443 -sni h2.lab8.test -n 100 -token $TF -label $T -server h2srv
    else
      $JAVA h2b.lab8.test h2.lab8.test ${TF/\/lab/} 100 0 $T h2srv 2>/dev/null | grep '^{'
    fi > out/D/$C-$T-seq-t4096.client.json
    docker rm -f l8-h2b >/dev/null 2>&1
    echo "$C $T $(cat out/D/$C-$T-seq-t4096.client.json)"
  done
done
echo PHASE_D_DONE
