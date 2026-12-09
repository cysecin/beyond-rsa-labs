#!/bin/bash
# Lab 10, Phase C (firmware): sign a 1 MiB firmware image with LMS (stateful hash-based signature, RFC 8554 /
# NIST SP 800-208) and check it with Mbed TLS the way a device would. Runs in l10-new (Ubuntu 26.10: Mbed TLS 3.6.7,
# OpenSSL 4.0.3, Python 3) with /lab = this folder. Lab keys stay in out/C/keys and are never published.
set -u
cd /lab; O=out/C; rm -rf $O; mkdir -p $O/keys $O/img $O/log
echo "step,tool,result,seconds,detail" > $O/fw.csv
add(){ echo "$1,$2,$3,$4,\"$(echo "$5" | tr '\r\n' '  ' | sed 's/"/""/g; s/  */ /g; s/ $//')\"" >> $O/fw.csv; }
gcc -O2 -Wall -o /tmp/lmsverify tools/lmsverify.c -lmbedcrypto
head -c 1048576 /dev/urandom > $O/img/fw-A.bin; head -c 1048576 /dev/urandom > $O/img/fw-B.bin
K=$O/keys/fwkey
r=$(python3 tools/lms_tool.py genkey $K); add genkey_H10_W8 pyhsslms-2.0.1 ok "$(echo $r | cut -d, -f2)" "1,024 signatures in total; public $(stat -c %s $K.pub) B, private (state) $(stat -c %s $K.prv) B"
r=$(python3 tools/lms_tool.py sign $K $O/img/fw-A.bin); add sign_fw-A pyhsslms-2.0.1 "$(echo $r | cut -d, -f3)" "$(echo $r | cut -d, -f2)" "signature $(stat -c %s $O/img/fw-A.bin.sig) B; remaining $(python3 tools/lms_tool.py remaining $K)"
r=$(python3 tools/lms_tool.py verify $K $O/img/fw-A.bin); add verify_fw-A pyhsslms-2.0.1 "$(echo $r | cut -d, -f3)" "$(echo $r | cut -d, -f2)" "reference code"
out=$(/tmp/lmsverify $K.pub $O/img/fw-A.bin.sig $O/img/fw-A.bin 1000); rc=$?; add verify_fw-A mbedtls-3.6.7 $([ $rc = 0 ] && echo VALID || echo INVALID) "" "$out"
# a changed image must fail
cp $O/img/fw-A.bin /tmp/fw-X.bin; printf '\x01' | dd of=/tmp/fw-X.bin bs=1 seek=1000 conv=notrunc status=none; cp $O/img/fw-A.bin.sig /tmp/fw-X.bin.sig
out=$(/tmp/lmsverify $K.pub /tmp/fw-X.bin.sig /tmp/fw-X.bin); rc=$?; add verify_changed_image mbedtls-3.6.7 $([ $rc = 0 ] && echo VALID || echo INVALID) "" "one byte changed at offset 1000: $out"
# the state trap: a copy of the private key file (a backup, a VM snapshot, a second build server) signs with the same one-time key
cp $K.prv $O/keys/fwkey-copy.prv; cp $K.pub $O/keys/fwkey-copy.pub
cp $O/img/fw-A.bin $O/img/fw-A2.bin
python3 tools/lms_tool.py sign $K $O/img/fw-A2.bin >/dev/null
python3 tools/lms_tool.py sign $O/keys/fwkey-copy $O/img/fw-B.bin >/dev/null
for f in fw-A2 fw-B; do out=$(/tmp/lmsverify $K.pub $O/img/$f.bin.sig $O/img/$f.bin); rc=$?; add reuse_$f mbedtls-3.6.7 $([ $rc = 0 ] && echo VALID || echo INVALID) "" "$out"; done
add reuse_state pyhsslms-2.0.1 info "" "original key says $(python3 tools/lms_tool.py remaining $K) left; the copy says $(python3 tools/lms_tool.py remaining $O/keys/fwkey-copy) left"
# sizes of other signature types on the same image, made with OpenSSL 4.0.3 (for scale)
echo "algorithm,public_key_der_bytes,signature_bytes" > $O/sizes.csv
echo "LMS SHA256 M32 H10 / LMOTS W8 (raw; HSS adds 4 each),56,1452" >> $O/sizes.csv
T=$(mktemp -d)
for a in "EC P-256|EC|-pkeyopt ec_paramgen_curve:P-256|dgst" "RSA-3072|RSA|-pkeyopt rsa_keygen_bits:3072|dgst" "Ed25519|ED25519||raw" "ML-DSA-44|ML-DSA-44||raw" "ML-DSA-65|ML-DSA-65||raw" "ML-DSA-87|ML-DSA-87||raw" "SLH-DSA-SHA2-128s|SLH-DSA-SHA2-128s||raw" "SLH-DSA-SHA2-128f|SLH-DSA-SHA2-128f||raw"; do
  IFS='|' read nm alg opt mode <<< "$a"; openssl genpkey -algorithm $alg $opt -out $T/k.pem 2>/dev/null; openssl pkey -in $T/k.pem -pubout -outform DER -out $T/p.der
  if [ $mode = dgst ]; then openssl dgst -sha256 -sign $T/k.pem -out $T/s.bin $O/img/fw-A.bin; else openssl pkeyutl -sign -rawin -inkey $T/k.pem -in $O/img/fw-A.bin -out $T/s.bin; fi
  echo "$nm,$(stat -c %s $T/p.der),$(stat -c %s $T/s.bin)" >> $O/sizes.csv; done
rm -rf $T; cp /tmp/lmsverify $O/log/lmsverify-ubuntu26.10; echo done
