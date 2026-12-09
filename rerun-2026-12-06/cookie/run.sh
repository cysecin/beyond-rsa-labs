#!/bin/sh
# Cookie lab re-run (6 Dec 2026). Usage: sh run.sh   Output: out/cookie_results.csv, out/versions.txt
set -eu
cd "$(dirname "$0")"
IMG=mcr.microsoft.com/playwright:v1.65.2-noble
[ -f tls.key ] || openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout tls.key -out tls.crt \
  -days 30 -subj "/CN=127.0.0.1" -addext "subjectAltName=IP:127.0.0.1" 2>/dev/null
docker run --rm -v "$PWD:/lab" -v "$PWD/../pw:/pw:ro" -w /lab $IMG node cookie_test.js
{ echo "run at: $(date -u +%Y-%m-%dT%H:%MZ)"; echo "image $IMG: $(docker image inspect -f '{{index .RepoDigests 0}}' $IMG)"
  echo "node: $(docker run --rm $IMG node --version)"; } > out/versions.txt
