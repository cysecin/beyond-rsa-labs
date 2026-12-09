#!/usr/bin/env bash
# CysecIn PQC research, Lab 4x supplement 2 (6 Dec 2026): what key exchange costs, on the same pinned core, after the
# signing rounds, and SLH-DSA signing. Same commands as the 4 Dec Lab 4 (`openssl speed -seconds 3 ML-KEM-768
# X25519MLKEM768 ecdhx25519` and `... SLH-DSA-SHA2-128s SLH-DSA-SHA2-128f`), now on OpenSSL 3.5.9 (Debian 13, inside
# nginx:1.31.10), 3 rounds.
# Usage: bash run_kem.sh   Output: out/kem/r<round>.txt, out/kem/slh-r<round>.txt
set -uo pipefail
LAB="$(cd "$(dirname "$0")" && pwd)"; CPU="${CPU:-1}"; ROUNDS="${ROUNDS:-3}"; SECS="${SECS:-3}"
mkdir -p "$LAB/out/kem"
for r in $(seq 1 "$ROUNDS"); do
  echo "[$(date -u +%H:%M:%S)] key exchange round $r/$ROUNDS"
  docker run --rm --cpuset-cpus="$CPU" nginx:1.31.10 openssl speed -seconds "$SECS" ML-KEM-768 X25519MLKEM768 ecdhx25519 \
    > "$LAB/out/kem/r$r.txt" 2>&1
  docker run --rm --cpuset-cpus="$CPU" nginx:1.31.10 openssl speed -seconds "$SECS" SLH-DSA-SHA2-128s SLH-DSA-SHA2-128f \
    > "$LAB/out/kem/slh-r$r.txt" 2>&1
done
