#!/bin/sh
# Lab #3 re-run (6 Dec 2026): the classical ECDSA chain in the shape public sites use once P-256 CA keys are out of
# Chrome's root program (Chrome 164): an ECDSA P-384 root and intermediate (signed with SHA-384) and a P-256 server key.
# Runs inside nginx:1.31.10 (Debian 13, OpenSSL 3.5.9) after gen_certs.sh, whose extension files it reuses. Appends its
# row to out/cert_sizes.csv and saves the server key's SPKI hash, which the browser test trusts and nothing else.
set -eu
W=/lab/work; cd $W; A=EC-P384CA; mkdir -p $A; cd $A
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-384 -out root.key 2>/dev/null
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-384 -out int.key 2>/dev/null
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out leaf.key 2>/dev/null
openssl req -x509 -new -sha384 -key root.key -subj "/O=CysecIn Lab/CN=Lab Root $A" -days 30 -out root.crt
openssl req -new -key int.key -subj "/O=CysecIn Lab/CN=Lab Intermediate $A" -out int.csr
openssl x509 -req -sha384 -in int.csr -CA root.crt -CAkey root.key -CAcreateserial -days 30 -extfile ../int.ext -out int.crt 2>/dev/null
openssl req -new -key leaf.key -subj "/CN=lab.test" -out leaf.csr
openssl x509 -req -sha384 -in leaf.csr -CA int.crt -CAkey int.key -CAcreateserial -days 30 -extfile ../leaf.ext -out leaf.crt 2>/dev/null
openssl verify -CAfile root.crt -untrusted int.crt leaf.crt
cat leaf.crt int.crt > chain.crt
r=$(openssl x509 -in root.crt -outform DER | wc -c); i=$(openssl x509 -in int.crt -outform DER | wc -c); l=$(openssl x509 -in leaf.crt -outform DER | wc -c)
pk=$(openssl pkey -in leaf.key -pubout -outform DER | wc -c)
printf 'x' > m.bin; openssl dgst -sha256 -sign leaf.key -out s.bin m.bin; sg=$(wc -c < s.bin)
echo "$A,$r,$i,$l,$((i+l)),$pk,$sg" >> /lab/out/cert_sizes.csv
for c in root int leaf; do printf '%s: ' $c; openssl x509 -in $c.crt -noout -text | grep -E "Signature Algorithm|ASN1 OID|NIST CURVE" | head -3 | tr -s ' ' | tr '\n' ' '; echo; done > /lab/out/p384_chain_algorithms.txt
openssl x509 -in leaf.crt -pubkey -noout | openssl pkey -pubin -outform DER | openssl dgst -sha256 -binary | base64 > /lab/out/ec_leaf_spki_sha256.txt
chmod 644 *.key
tail -1 /lab/out/cert_sizes.csv; cat /lab/out/p384_chain_algorithms.txt
