#!/bin/sh
# CysecIn PQC research, Lab #4: how fast is post-quantum signing and key exchange next to today's algorithms?
# OpenSSL 3.5 "speed", one CPU core, 3 seconds per operation. Runs inside nginx:1.29 (Debian 13, OpenSSL 3.5.5).
openssl version > /lab/out/versions.txt; grep -m1 "model name" /proc/cpuinfo >> /lab/out/versions.txt; nproc >> /lab/out/versions.txt
openssl speed -seconds 3 ML-DSA-44 ML-DSA-65 ML-DSA-87 ecdsap256 rsa2048 ed25519 > /lab/out/speed_sig.txt 2>&1
openssl speed -seconds 3 SLH-DSA-SHA2-128s SLH-DSA-SHA2-128f >> /lab/out/speed_sig.txt 2>&1
openssl speed -seconds 3 ML-KEM-768 X25519MLKEM768 ecdhx25519 > /lab/out/speed_kem.txt 2>&1
