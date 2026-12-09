#!/bin/sh
# CysecIn PQC 2027 Research, Recorded Lab #1. Needs only Docker. Usage: sh run_lab.sh
set -eu
cd "$(dirname "$0")"
docker run --rm -v "$PWD":/lab nginx:1.29 sh /lab/inside.sh
echo; echo "== JWT in an Authorization header =="; sed "s/,/  |  /g" out/jwt_results.csv
echo; cat out/cookie_results.txt
echo; echo "== TLS ClientHello =="; sed "s/,/  |  /g" out/clienthello_results.csv
echo; echo "== What the client gets back =="; cat out/rejection_response.txt
