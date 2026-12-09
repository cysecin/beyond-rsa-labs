#!/bin/sh
# Run D2 (6 Dec 2026), TLS only: nginx and Apache as each supported LTS distribution ships them, certificate only.
# Replaces the 4 Dec "older builds" (old Docker Hub tags, one of them on OpenSSL 1.1.1w, end of life since 2023).
set -eu
cd "$(dirname "$0")"; L="$PWD"; mkdir -p out work
NET=pqclab6d; docker network create $NET >/dev/null 2>&1 || true
CL=nginx:1.31.10
docker run --rm -v "$L":/lts $CL sh -c 'cd /lts/work && openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout srv.key -out srv.crt -days 30 -subj /CN=lab 2>/dev/null && chmod 644 srv.key srv.crt'
DISTROS="ubuntu2204 ubuntu2404 ubuntu2604"   # add debian12 debian13 alma9 alma10 once build_images.sh has built them
img() { case $1 in ubuntu2204) echo ubuntu:22.04;; ubuntu2404) echo ubuntu:24.04;; ubuntu2604) echo ubuntu:26.04;;
  debian12) echo debian:bookworm;; debian13) echo debian:trixie;; alma9) echo almalinux:9;; alma10) echo almalinux:10;; esac; }
for d in $DISTROS; do docker rm -f lts-$d >/dev/null 2>&1 || true
  docker run -d --network $NET -v "$L":/lts --name lts-$d lts/$d:1 sh /lts/serve.sh >/dev/null; done
for d in $DISTROS; do i=0; until docker exec lts-$d test -f /tmp/up 2>/dev/null; do i=$((i+1)); [ $i -gt 60 ] && echo "lts-$d not up" && break; sleep 1; done; done
sleep 3
docker run --rm --network $NET -v "$L":/lts -e DISTROS="$DISTROS" $CL sh /lts/probe.sh
for d in $DISTROS; do docker logs lts-$d > out/log_$d.txt 2>&1; docker rm -f lts-$d >/dev/null; done
{ for d in $DISTROS; do echo "$d: $(cat out/version_$d.txt)"; echo "  base image $(docker image inspect --format '{{index .RepoDigests 0}}' mirror.gcr.io/library/$(img $d))"; done
  echo "client: $(docker run --rm $CL openssl version)"; echo "run at: $(date -u +%Y-%m-%dT%H:%MZ)"; } > out/run-D2_versions.txt
rm -rf work; docker network rm $NET >/dev/null 2>&1 || true
echo done
