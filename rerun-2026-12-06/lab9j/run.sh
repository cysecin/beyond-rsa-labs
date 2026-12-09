#!/bin/bash
# Lab 9j (6 Dec 2026): what each Java line sends first over TLS on default settings.
# One listener records each ClientHello; each runtime connects 3 times from its own address with the default
# SSLSocketFactory. Usage: bash run.sh   Output: out/hellos.csv, out/versions.txt, out/run.log
set -eu
cd "$(dirname "$0")"
IMG_PY=python:3.15.2-slim
IMG_JDK=mcr.microsoft.com/openjdk/jdk:25-ubuntu                       # compiles Hello.java for Java 11 and later
declare -A JRE=([11]=mirror.gcr.io/library/eclipse-temurin:11-jre [17]=mirror.gcr.io/library/eclipse-temurin:17-jre
                [21]=eclipse-temurin:21.0.13.1_2-jre-noble [25]=eclipse-temurin:25.0.5.1_2-jre [27]=eclipse-temurin:27.0.1.1_4-jre)
clean() { docker rm -f l9j-listen >/dev/null 2>&1 || true; docker network rm lab9j >/dev/null 2>&1 || true; }
clean; trap clean EXIT
rm -rf out; mkdir -p out work
echo "start: $(date -u +%H:%M:%SZ)" | tee out/run.log
for v in 11 17; do docker pull -q ${JRE[$v]} >/dev/null; done
docker run --rm -v "$PWD:/lab" -w /lab $IMG_JDK javac --release 11 -d work Hello.java
docker network create --subnet 172.29.19.0/24 lab9j >/dev/null
echo "client,java,record_bytes,versions,groups,key_shares,signature_algorithms,mldsa_in_signature_algorithms" > out/hellos.csv
docker run -d --name l9j-listen --network lab9j --ip 172.29.19.2 -v "$PWD:/lab" $IMG_PY python3 -I -u /lab/listener.py 8443 /lab/work/raw.csv >/dev/null
sleep 2
: > work/raw.csv; : > out/versions.txt
for v in 11 17 21 25 27; do
  for i in 1 2 3; do
    docker run --rm --network lab9j --ip 172.29.19.$v -v "$PWD/work:/w:ro" ${JRE[$v]} java -cp /w Hello 172.29.19.2 8443 \
      2>&1 | tee -a out/run.log | sed "s/^/[$v #$i] /"
  done
  echo "java $v: $(docker run --rm ${JRE[$v]} java -version 2>&1 | tr '\n' ' ') image $(docker image inspect -f '{{index .RepoDigests 0}}' ${JRE[$v]} 2>/dev/null || echo local)" >> out/versions.txt
done
sleep 1
python3 - <<'PY'
import csv
lab = {f"172.29.19.{v}": f"Java {v}" for v in (11, 17, 21, 25, 27)}
ver = {l.split(":")[0].split()[1]: l for l in open("out/versions.txt")}
with open("out/hellos.csv", "a", newline="") as fh:
    w = csv.writer(fh)
    for r in csv.reader(open("work/raw.csv")):
        v = lab[r[0]].split()[1]
        w.writerow([lab[r[0]], ver[v].split('"')[1] if '"' in ver[v] else "?"] + r[1:])
PY
cat out/hellos.csv
echo "host: $(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | sed 's/^ //'), $(nproc) CPUs, kernel $(uname -r)" >> out/versions.txt
echo "end: $(date -u +%H:%M:%SZ)" | tee -a out/run.log
