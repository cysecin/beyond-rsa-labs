# Lab 4: signing and key exchange speed, first pass

OpenSSL's own `openssl speed` on one CPU core, 3 seconds per operation, in the `nginx:1.29` image (Debian 13,
OpenSSL 3.5). Signatures: ML-DSA-44, ML-DSA-65, ML-DSA-87, ECDSA P-256, RSA-2048, Ed25519, SLH-DSA-SHA2-128s and
SLH-DSA-SHA2-128f. Key exchange: ML-KEM-768, X25519MLKEM768 and X25519.

    mkdir -p out && docker run --rm -v "$PWD":/lab nginx:1.29 sh /lab/run.sh

Output lands in `out/`, with the OpenSSL version and CPU model. [`../lab4x_fair_race/`](../lab4x_fair_race/) runs
the same comparison across 10 implementations.
