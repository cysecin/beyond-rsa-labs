#!/bin/bash
# Phase A: 7 clients x 5 tokens x 100 calls, one after another, against h2srv advertising the default 4,096-byte
# header table; A2: the same with h2srv advertising 65,536 bytes (signed tokens only).
cd "$(dirname "$0")"
for C in chromium firefox webkit curl go java node; do
  for T in none ES256 ML-DSA-44 ML-DSA-65 ML-DSA-87; do ./runone.sh A $C $T 100 seq 4096; done
done
for C in chromium firefox webkit curl go java node; do
  for T in ES256 ML-DSA-44 ML-DSA-65 ML-DSA-87; do ./runone.sh A2 $C $T 100 seq 65536; done
done
echo PHASE_A_DONE
