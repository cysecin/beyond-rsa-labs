#!/bin/sh
# CysecIn PQC research, Lab 5 re-run (6 Dec 2026): can each JWT library verify an ML-DSA-65 token, on the newest
# release of each runtime and on the LTS lines in wide use? Versions: ../VERSIONS.md. Needs only Docker.
set -eu
cd "$(dirname "$0")"; L="$PWD"; mkdir -p out keys; rm -f out/*.csv
# Behind an HTTPS proxy, HTTPS_PROXY passes through to the containers; if the proxy inspects TLS, set PROXY_CA to its CA file.
PX="--network host ${HTTPS_PROXY:+-e HTTPS_PROXY=$HTTPS_PROXY -e https_proxy=$HTTPS_PROXY} ${PROXY_CA:+-v $PROXY_CA:/ca.crt:ro -e SSL_CERT_FILE=/ca.crt -e NODE_EXTRA_CA_CERTS=/ca.crt -e PIP_CERT=/ca.crt}"
q() { docker run --rm $PX -v "$L":/lab "$@"; }
# 1. Tokens and public keys, made by Node.js 26.14.0 (OpenSSL 3.5) and self-checked.
q -w /lab node:26.14.0-slim node gen.mjs > out/gen.txt
# 2. Node.js libraries: jose, jsonwebtoken, fast-jwt on Node.js 26 (newest, LTS), 24 (LTS) and 22 (LTS).
q -w /lab/node node:26.14.0-slim sh -c 'rm -rf node_modules package*.json; npm init -y >/dev/null; npm i --silent --no-audit --no-fund jose@6.3.0 jsonwebtoken@9.0.3 fast-jwt@6.3.7'
for v in 26.14.0 24.23.0 22.23.5; do q -w /lab/node node:$v-slim node test.mjs > /dev/null; mv out/node.csv out/node-$v.csv; done
# 3. Python libraries on Python 3.15.2 (newest) and 3.13.18.
for v in 3.15.2 3.13.18; do
  q -w /lab python:$v-slim sh -c 'pip install -q --root-user-action=ignore --disable-pip-version-check jwcrypto==1.6.3 PyJWT==2.15.1 joserfc==1.8.0 Authlib==1.9.11 python-jose==3.5.0 cryptography==51.0.1 >/dev/null && python -I python/test.py' > /dev/null
  mv out/python.csv out/python-$v.csv; done
# 4. Go libraries on Go 1.27.4 (newest) and 1.26.11 (the other supported release).
q -w /lab/go golang:1.27 sh -c 'go run . >/dev/null && mv ../out/go.csv ../out/go-1.27.4.csv && GOTOOLCHAIN=go1.26.11 go run . >/dev/null && mv ../out/go.csv ../out/go-1.26.11.csv'
# 5. Java libraries (with Bouncy Castle 1.87 loaded) on Java 25 and 21 (LTS) and 27 (newest), compiled once for 21.
q -w /lab/java mcr.microsoft.com/openjdk/jdk:25-ubuntu sh -c 'rm -rf build && javac --release 21 -cp "lib/*" -d build src/main/java/Lab5.java'
for img in eclipse-temurin:25.0.5.1_2-jre eclipse-temurin:21.0.13.1_2-jre-noble eclipse-temurin:27.0.1.1_4-jre; do
  q -w /lab/java $img java -cp "build:lib/*" Lab5 > /dev/null; v=$(docker run --rm $img java -XshowSettings:properties -version 2>&1 | sed -n 's/.*java.runtime.version = //p'); mv out/java.csv out/java-$v.csv; done
# Everything in one file, and what ran.
cat out/node-*.csv out/python-*.csv out/go-*.csv out/java-*.csv > out/all_libraries.csv
{ for f in java/lib/*.jar; do echo "$(sha256sum $f | cut -c1-16) $(basename $f)"; done
  for i in node:26.14.0-slim node:24.23.0-slim node:22.23.5-slim python:3.15.2-slim python:3.13.18-slim golang:1.27 mcr.microsoft.com/openjdk/jdk:25-ubuntu eclipse-temurin:25.0.5.1_2-jre eclipse-temurin:21.0.13.1_2-jre-noble eclipse-temurin:27.0.1.1_4-jre; do
    echo "$i $(docker image inspect --format '{{index .RepoDigests 0}}' $i 2>/dev/null)"; done
  echo "run at: $(date -u +%Y-%m-%dT%H:%MZ)"; } > out/versions.txt
echo done
