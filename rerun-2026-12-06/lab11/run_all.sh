#!/bin/bash
# Lab 11 re-run, 6 Dec 2026: fresh certificates, the eapol_test image, then every run with 5 sign-ins per method and
# certificate (the 5 Dec remote runs had 3). Usage: bash run_all.sh   Output: ./out
set -eu
cd "$(dirname "$0")"
IMG_R=mirror.gcr.io/freeradius/freeradius-server:latest
echo "start: $(date -u +%H:%M:%SZ)"
rm -rf certs out; mkdir -p certs out
docker run --rm -v "$PWD/certs:/c" -v "$PWD/gen_certs.sh:/g.sh:ro" --entrypoint sh $IMG_R /g.sh > out/gen_certs.log 2>&1
for a in certs/*/; do cat $a/root.crt $a/int.crt > $a/ca-bundle.pem; done
cp certs/sizes.csv out/cert_sizes.csv
docker build -q -t lab11/eapol:1 -f Dockerfile.eapol . > out/build.log 2>&1
for r in stock server13 tls13x tls13 pqcerts leafonly groupsexample remote-stock remote remote-leafonly; do
  bash run.sh $r
done
echo "end: $(date -u +%H:%M:%SZ)"
