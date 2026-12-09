#!/bin/sh
# CysecIn PQC research, Lab #3: post-quantum certificates in the TLS handshake.
# Re-run 6 Dec 2026: runs inside nginx:1.31.10 (Debian 13, OpenSSL 3.5.9). Makes a root, an intermediate and a server certificate for each
# signature algorithm, all three in the same algorithm, and records the size of each certificate (DER bytes).
set -eu
W=/lab/work; mkdir -p $W; cd $W
printf 'basicConstraints=critical,CA:TRUE\nkeyUsage=critical,keyCertSign,cRLSign\nsubjectKeyIdentifier=hash\n' > ca.ext
printf 'basicConstraints=critical,CA:TRUE,pathlen:0\nkeyUsage=critical,keyCertSign,cRLSign\nsubjectKeyIdentifier=hash\nauthorityKeyIdentifier=keyid\n' > int.ext
printf 'basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=serverAuth\nsubjectAltName=DNS:lab.test\nsubjectKeyIdentifier=hash\nauthorityKeyIdentifier=keyid\n' > leaf.ext
echo "alg,root_der_bytes,intermediate_der_bytes,leaf_der_bytes,chain_sent_bytes,public_key_bytes,signature_bytes" > /lab/out/cert_sizes.csv
key() { case "$1" in
  EC-P256) openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$2" 2>/dev/null ;;
  RSA-2048) openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$2" 2>/dev/null ;;
  *) openssl genpkey -algorithm "$1" -out "$2" 2>/dev/null ;;
esac; }
for A in EC-P256 RSA-2048 ML-DSA-44 ML-DSA-65 ML-DSA-87 SLH-DSA-SHA2-128s; do
  mkdir -p $A; cd $A
  key $A root.key; key $A int.key; key $A leaf.key
  openssl req -x509 -new -key root.key -subj "/O=CysecIn Lab/CN=Lab Root $A" -days 30 -extensions v3 -config /dev/null \
     -out root.crt 2>/dev/null || openssl req -x509 -new -key root.key -subj "/O=CysecIn Lab/CN=Lab Root $A" -days 30 -out root.crt
  openssl req -new -key int.key -subj "/O=CysecIn Lab/CN=Lab Intermediate $A" -out int.csr
  openssl x509 -req -in int.csr -CA root.crt -CAkey root.key -CAcreateserial -days 30 -extfile ../int.ext -out int.crt 2>/dev/null
  openssl req -new -key leaf.key -subj "/CN=lab.test" -out leaf.csr
  openssl x509 -req -in leaf.csr -CA int.crt -CAkey int.key -CAcreateserial -days 30 -extfile ../leaf.ext -out leaf.crt 2>/dev/null
  openssl verify -CAfile root.crt -untrusted int.crt leaf.crt >/dev/null
  cat leaf.crt int.crt > chain.crt
  r=$(openssl x509 -in root.crt -outform DER | wc -c); i=$(openssl x509 -in int.crt -outform DER | wc -c); l=$(openssl x509 -in leaf.crt -outform DER | wc -c)
  pk=$(openssl pkey -in leaf.key -pubout -outform DER | wc -c)
  printf 'x' > m.bin; openssl pkeyutl -sign -inkey leaf.key -rawin -in m.bin -out s.bin 2>/dev/null || openssl dgst -sha256 -sign leaf.key -out s.bin m.bin; sg=$(wc -c < s.bin)
  echo "$A,$r,$i,$l,$((i+l)),$pk,$sg" >> /lab/out/cert_sizes.csv
  chmod 644 *.key; cd ..
done
cat /lab/out/cert_sizes.csv
