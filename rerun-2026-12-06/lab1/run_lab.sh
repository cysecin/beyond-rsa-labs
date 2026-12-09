#!/bin/sh
# CysecIn PQC 2027 Research, Lab 1 re-run (6 Dec 2026) on the pinned NGINX 1.31.10 image (Debian 13, OpenSSL 3.5.9).
# Needs only Docker. Usage: sh run_lab.sh
set -eu
cd "$(dirname "$0")"
docker run --rm -v "$PWD":/lab nginx:1.31.10 sh /lab/inside.sh
echo; echo "== JWT in an Authorization header =="; sed "s/,/  |  /g" out/jwt_results.csv
echo; cat out/cookie_results.txt
echo; echo "== TLS ClientHello =="; sed "s/,/  |  /g" out/clienthello_results.csv
echo; echo "== What the client gets back =="; cat out/rejection_response.txt
