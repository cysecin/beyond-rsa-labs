#!/bin/bash
# Phase B wire runs: Chromium, page plus 100 calls, to each real server over HTTP/2 and HTTP/3 (Node: HTTP/2 only),
# with no token, ES256 and the three ML-DSA levels; payload bytes counted from a capture in the client's namespace.
cd "$(dirname "$0")"
for S in nginx envoy haproxy caddy node; do
  for P in h2 h3; do
    [ $S = node ] && [ $P = h3 ] && continue
    for T in none ES256 ML-DSA-44 ML-DSA-65 ML-DSA-87; do ./wire.sh $S $P $T >/dev/null; done
  done
done
echo PHASE_B_WIRE_DONE
