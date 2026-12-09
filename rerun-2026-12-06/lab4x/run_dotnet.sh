#!/usr/bin/env bash
# CysecIn PQC research, Lab 4x supplement: .NET 10 (run after the main rounds, same machine, same core).
# .NET on Linux signs through the system OpenSSL, so it runs on three official .NET 10 images: the default one
# (Ubuntu 24.04, OpenSSL 3.0) and two with OpenSSL 3.5 (Alpine 3.24, Ubuntu 26.04). OpenSSL 3.5.9 (Debian 13,
# the main rounds' build) runs again in every round as a control, so these numbers can be set beside the main table.
# Usage: bash run_dotnet.sh   (after run.sh; needs docker and the images below)
set -uo pipefail
LAB="$(cd "$(dirname "$0")" && pwd)"; WORK="${WORK:-$HOME/work/lab4x}"
CPU="${CPU:-1}"; ROUNDS="${ROUNDS:-3}"; SECS="${SECS:-3}"
SDK=mcr.microsoft.com/dotnet/sdk:10.0-alpine3.24
IMGS="runtime:10.0 runtime:10.0-alpine3.24 runtime:10.0-resolute"
OSSL35_IMG=nginx:1.31.10
log(){ echo "[$(date -u +%H:%M:%S)] $*"; }
mkdir -p "$WORK/dotnet" && cp "$LAB"/bench/dotnet/Program.cs "$LAB"/bench/dotnet/Bench.csproj "$WORK/dotnet/"
docker run --rm -v "$WORK/dotnet:/src" -w /src $SDK dotnet publish -c Release -o /src/out --nologo > "$WORK/logs/dotnet-build.log" 2>&1 || { log "build failed"; exit 1; }
for r in $(seq 1 "$ROUNDS"); do
  o="$WORK/raw-extra-1206/r$r"; rm -rf "$o"; mkdir -p "$o"
  log "round $r/$ROUNDS: OpenSSL 3.5.9 control"
  docker run --rm --cpuset-cpus="$CPU" $OSSL35_IMG openssl speed -seconds "$SECS" ML-DSA-44 ML-DSA-65 ML-DSA-87 ecdsap256 ed25519 rsa2048 > "$o/openssl35-control.txt" 2>&1
  for i in $IMGS; do
    log "round $r/$ROUNDS: .NET 10 on $i"
    docker run --rm --cpuset-cpus="$CPU" -v "$WORK/dotnet/out:/app" mcr.microsoft.com/dotnet/$i dotnet /app/Bench.dll "$SECS" > "$o/dotnet-${i#runtime:}.csv" 2>&1
  done
  mkdir -p "$LAB/out/raw-extra" && cp -r "$o" "$LAB/out/raw-extra/"
done
log "done"
