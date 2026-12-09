#!/bin/bash
# Phase B2: how many token-sized headers each server takes in one request before it refuses. Go client, a fresh
# connection for every size; 1 to 8 headers each carrying the same token (Authorization, then X-Token-2...).
cd "$(dirname "$0")"
mkdir -p out/B
: > out/B/limits.jsonl
for S in nginx envoy haproxy caddy node; do
  for P in h1 h2 h3; do
    [ $S = node ] && [ $P = h3 ] && continue
    for T in ES256 ML-DSA-44 ML-DSA-65 ML-DSA-87; do
      docker exec l8-client /lab/tools/lab8 limits -url https://$S.lab8.test/api/limit -sni $S.lab8.test \
        -token /lab/tokens/$T.jwt -max 8 -proto $P -label "$S $T" | sed "s/^{/{\"server\":\"$S\",\"token\":\"$T\",/" >> out/B/limits.jsonl
    done
  done
done
echo PHASE_B2_DONE
