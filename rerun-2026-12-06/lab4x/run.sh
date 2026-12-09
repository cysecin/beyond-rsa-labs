#!/usr/bin/env bash
# CysecIn PQC research, Lab 4x "The fair race".
# ML-DSA, ECDSA, Ed25519 and RSA signing on one pinned core.
# Same machine, same core, same 3-second runs for
# 8 libraries / 10 implementations, each built from a pinned source, 3 interleaved rounds, every raw output kept.
# Re-run 6 Dec 2026 on the pinned list (../VERSIONS.md): BoringSSL main of 6 Dec, OpenSSL 3.5.9 (Debian 13), on this
# lab's current machine, with its full CPU details saved (out/cpu_*.txt). Builds of unchanged pins are reused from
# $WORK (same tag, same commit, recorded in versions.txt); raw output goes to new folders.
# Usage: bash run.sh [build|bench|all]   (default: all)
# Needs: git, cmake, ninja, gcc/g++, perl, go, curl, docker, taskset, python3. Free; nothing leaves the machine
# except source and package downloads.
set -uo pipefail
LAB="$(cd "$(dirname "$0")" && pwd)"
WORK="${WORK:-$HOME/work/lab4x}"
CPU="${CPU:-1}"; ROUNDS="${ROUNDS:-3}"; SECS="${SECS:-3}"
OSSL_TAG=openssl-4.1.1
OQS_TAG=0.16.0
AWSLC_TAG=v5.15.0
BSSL_REV=3ee9d4fa365890a2d180ee809764895c8e4f007f   # BoringSSL has no releases: main as of 2026-12-06
BSSL=boringssl-${BSSL_REV:0:7}
GO_TC=go1.27.4
BC_VER=1.87
JDK_IMG=mcr.microsoft.com/openjdk/jdk:25-ubuntu  # OpenJDK 25 (Microsoft build)
OSSL35_IMG=nginx:1.31.10                           # Debian 13 package, OpenSSL 3.5.9 (Lab 4 ran 3.5.5 in nginx:1.29)
SIGALGS="ML-DSA-44 ML-DSA-65 ML-DSA-87 ecdsap256 ed25519 rsa2048"
SRC=$WORK/src; BLD=$WORK/build; RAW=$WORK/raw-1206; LOGS=$WORK/logs
mkdir -p "$SRC" "$BLD" "$RAW" "$LOGS" "$LAB/out/raw"
log(){ echo "[$(date -u +%H:%M:%S)] $*"; }

get(){ # dir url tag-or-commit
  [ -d "$SRC/$1/.git" ] && return 0
  if [[ "$3" =~ ^[0-9a-f]{40}$ ]]; then
    git init -q "$SRC/$1" && git -C "$SRC/$1" fetch -q --depth 1 "$2" "$3" && git -C "$SRC/$1" -c advice.detachedHead=false checkout -q FETCH_HEAD
  else git -c advice.detachedHead=false clone -q --depth 1 --branch "$3" "$2" "$SRC/$1"; fi
}
b_openssl4(){
  get openssl4 https://github.com/openssl/openssl.git $OSSL_TAG || return 1
  [ -x "$SRC/openssl4/apps/openssl" ] && return 0
  (cd "$SRC/openssl4" && { [ -f Makefile ] || ./Configure no-shared no-tests no-docs; } && make -j"$(nproc)" build_sw) > "$LOGS/openssl4.log" 2>&1
}
b_liboqs(){ # flavour [extra cmake flags]
  get liboqs https://github.com/open-quantum-safe/liboqs.git $OQS_TAG || return 1
  local b="$BLD/liboqs-$1"; shift
  [ -x "$b/tests/speed_sig" ] && return 0
  { cmake -S "$SRC/liboqs" -B "$b" -GNinja -DCMAKE_BUILD_TYPE=Release -DOQS_USE_OPENSSL=OFF \
      -DOQS_MINIMAL_BUILD="SIG_ml_dsa_44;SIG_ml_dsa_65;SIG_ml_dsa_87" "$@" && ninja -C "$b" speed_sig; } > "$LOGS/$(basename "$b").log" 2>&1
}
b_awslc(){
  get aws-lc https://github.com/aws/aws-lc.git $AWSLC_TAG || return 1
  [ -x "$BLD/aws-lc/tool/bssl" ] && return 0
  { cmake -S "$SRC/aws-lc" -B "$BLD/aws-lc" -GNinja -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=OFF -DDISABLE_GO=ON \
      -DDISABLE_PERL=ON && ninja -C "$BLD/aws-lc" bssl; } > "$LOGS/aws-lc.log" 2>&1
}
b_boringssl(){
  get $BSSL https://github.com/google/boringssl.git $BSSL_REV || return 1
  [ -x "$BLD/$BSSL/bssl_bench" ] && return 0
  { cmake -S "$SRC/$BSSL" -B "$BLD/$BSSL" -GNinja -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=ON \
      && ninja -C "$BLD/$BSSL" bssl_bench; } > "$LOGS/$BSSL.log" 2>&1
}
b_go(){
  mkdir -p "$WORK/go" && cp "$LAB"/bench/go/main.go "$LAB"/bench/go/go.mod "$LAB"/bench/go/go.sum "$WORK/go/" &&
  (cd "$WORK/go" && GOTOOLCHAIN=$GO_TC go build -trimpath -o bench-go .) > "$LOGS/go.log" 2>&1
}
b_java(){
  mkdir -p "$WORK/java" && cp "$LAB/bench/Bench.java" "$WORK/java/" || return 1
  local jar="$WORK/java/bcprov.jar" path="org/bouncycastle/bcprov-jdk18on/$BC_VER/bcprov-jdk18on-$BC_VER.jar" i base
  for i in 1 2 3 4; do   # Maven Central answers 429 now and then; keep the jar only if its SHA-1 matches
    [ -f "$jar" ] && break
    for base in https://repo1.maven.org/maven2 https://repo.maven.apache.org/maven2; do
      curl -sSfL -o "$jar.tmp" "$base/$path" && [ "$(sha1sum < "$jar.tmp" | cut -c1-40)" = "$(curl -sSfL "$base/$path.sha1" | cut -c1-40)" ] \
        && mv "$jar.tmp" "$jar" && break
    done; [ -f "$jar" ] || sleep $((i * 15))
  done
  [ -f "$jar" ] || { log "Bouncy Castle download failed"; return 1; }
  { have_img $JDK_IMG && docker run --rm -v "$WORK/java:/w" -w /w $JDK_IMG javac Bench.java; } > "$LOGS/java.log" 2>&1
}
have_img(){ docker image inspect "$1" >/dev/null 2>&1 || docker pull -q "$1"; }
build(){
  log "building 8 libraries from pinned sources (logs: $LOGS)"
  { b_openssl4 || log "BUILD FAILED: OpenSSL 4"; b_liboqs auto || log "BUILD FAILED: liboqs auto"
    b_liboqs generic -DOQS_DIST_BUILD=OFF -DOQS_OPT_TARGET=generic || log "BUILD FAILED: liboqs generic"; } &
  { b_awslc || log "BUILD FAILED: AWS-LC"; b_boringssl || log "BUILD FAILED: BoringSSL"; } &
  { b_go || log "BUILD FAILED: Go"; b_java || log "BUILD FAILED: Java"; } &
  wait; have_img $OSSL35_IMG || log "MISSING IMAGE: $OSSL35_IMG"; log "builds done"
}
versions(){
  { echo "Lab 4x run started $(date -u '+%Y-%m-%d %H:%M UTC'); pinned to CPU $CPU; $ROUNDS interleaved rounds; $SECS s per operation"
    grep -m1 'model name' /proc/cpuinfo
    echo "cores: $(nproc); CPU features used by these libraries: $(grep -m1 '^flags' /proc/cpuinfo | grep -o -w -E 'avx2|avx512f|avx512bw|avx512vl|bmi2|adx|sha_ni|vaes' | sort -u | tr '\n' ' ')"
    echo "kernel: $(uname -r); host compiler: $(gcc --version | head -1); $(cmake --version | head -1); Docker $(docker version --format '{{.Server.Version}}')"
    echo "OpenSSL 3.5.9: image $OSSL35_IMG ($(docker image inspect --format '{{index .RepoDigests 0}}' $OSSL35_IMG 2>/dev/null)): $(docker run --rm $OSSL35_IMG openssl version)"
    echo "OpenSSL 4.1.1: tag $OSSL_TAG commit $(git -C "$SRC/openssl4" rev-parse HEAD 2>/dev/null): $("$SRC/openssl4/apps/openssl" version 2>/dev/null); ./Configure no-shared no-tests no-docs"
    echo "liboqs: tag $OQS_TAG commit $(git -C "$SRC/liboqs" rev-parse HEAD 2>/dev/null); 'auto' = default build, picks AVX2 code at run time; 'generic' = -DOQS_DIST_BUILD=OFF -DOQS_OPT_TARGET=generic (plain C); both -DOQS_USE_OPENSSL=OFF"
    echo "AWS-LC: tag $AWSLC_TAG commit $(git -C "$SRC/aws-lc" rev-parse HEAD 2>/dev/null); tool: bssl speed"
    echo "BoringSSL: commit $BSSL_REV ($(git -C "$SRC/$BSSL" log -1 --format=%cs 2>/dev/null)); tool: bssl_bench (Google Benchmark)"
    echo "Java: $JDK_IMG ($(docker image inspect --format '{{index .RepoDigests 0}}' $JDK_IMG 2>/dev/null)): $(docker run --rm $JDK_IMG java -version 2>&1 | tr '\n' ' ')"
    echo "Bouncy Castle: bcprov-jdk18on-$BC_VER.jar from Maven Central, SHA-1 $(sha1sum < "$WORK/java/bcprov.jar" 2>/dev/null | cut -c1-40)"
    echo "Go: $GO_TC; $(grep cloudflare/circl "$WORK/go/go.mod" | xargs)"
  } > "$LAB/out/versions.txt"
  lscpu > "$LAB/out/cpu_lscpu.txt" 2>&1; cp /proc/cpuinfo "$LAB/out/cpu_proc_cpuinfo.txt"
  { echo "pinned CPU: $CPU"; for f in /sys/devices/system/cpu/cpu$CPU/cpufreq/scaling_governor /sys/devices/system/cpu/cpu$CPU/cpufreq/scaling_cur_freq; do
      [ -r "$f" ] && echo "$f: $(cat "$f")" || echo "$f: not exposed in this VM"; done
    echo "load at start: $(cat /proc/loadavg)"; echo "other containers running at start:"; docker ps --format '{{.Names}} {{.Image}}'; } > "$LAB/out/cpu_state.txt"
}
pin(){ taskset -c "$CPU" "$@"; }
dk(){ docker run --rm --cpuset-cpus="$CPU" "$@"; }
round(){
  local r=$1 o="$RAW/r$1"; rm -rf "$o"; mkdir -p "$o"; echo "round $r start $(date -u +%H:%M:%S) load $(cat /proc/loadavg)" >> "$LAB/out/cpu_state.txt"
  log "round $r/$ROUNDS: OpenSSL 3.5.9"; dk $OSSL35_IMG openssl speed -seconds "$SECS" $SIGALGS > "$o/openssl35.txt" 2>&1
  if [ -x "$SRC/openssl4/apps/openssl" ]; then log "round $r/$ROUNDS: OpenSSL 4.1.1"
    pin "$SRC/openssl4/apps/openssl" speed -seconds "$SECS" $SIGALGS > "$o/openssl41.txt" 2>&1; fi
  for f in auto generic; do
    [ -x "$BLD/liboqs-$f/tests/speed_sig" ] || continue; log "round $r/$ROUNDS: liboqs $f"; : > "$o/liboqs-$f.txt"
    for a in ML-DSA-44 ML-DSA-65 ML-DSA-87; do pin "$BLD/liboqs-$f/tests/speed_sig" --duration "$SECS" "$a" >> "$o/liboqs-$f.txt" 2>&1; done
  done
  if [ -x "$BLD/aws-lc/tool/bssl" ]; then log "round $r/$ROUNDS: AWS-LC"
    pin "$BLD/aws-lc/tool/bssl" speed -timeout "$SECS" -filter 'MLDSA,ECDSA P-256,Ed25519,RSA 2048' > "$o/awslc.txt" 2>&1; fi
  if [ -x "$BLD/$BSSL/bssl_bench" ]; then log "round $r/$ROUNDS: BoringSSL"
    pin "$BLD/$BSSL/bssl_bench" --threads 1 --benchmark_min_time="${SECS}s" --benchmark_format=json \
      --benchmark_filter='BM_SpeedMLDSA(KeyGen|Sign|Verify)/|BM_SpeedECDSA(Sign|Verify)/p256|BM_SpeedEd25519(Sign|Verify)?/|BM_SpeedRSA(Sign|Verify)/2048' \
      > "$o/boringssl.json" 2> "$o/boringssl.err"; fi
  if [ -f "$WORK/java/Bench.class" ]; then
    log "round $r/$ROUNDS: Java 25"; dk -v "$WORK/java:/w" $JDK_IMG java -cp /w:/w/bcprov.jar Bench JDK "$SECS" > "$o/java.csv" 2>&1
    log "round $r/$ROUNDS: Bouncy Castle"; dk -v "$WORK/java:/w" $JDK_IMG java -cp /w:/w/bcprov.jar Bench BC "$SECS" > "$o/bc.csv" 2>&1; fi
  if [ -x "$WORK/go/bench-go" ]; then log "round $r/$ROUNDS: Go standard library + CIRCL"; pin "$WORK/go/bench-go" "$SECS" > "$o/go.csv" 2>&1; fi
  cp -r "$o" "$LAB/out/raw/"
}
bench(){ versions; for r in $(seq 1 "$ROUNDS"); do round "$r"; done; log "all rounds done"; }
case "${1:-all}" in
  build) build ;; bench) bench ;;
  all) build && bench ;;
  *) echo "usage: bash run.sh [build|bench|all]"; exit 2 ;;
esac
