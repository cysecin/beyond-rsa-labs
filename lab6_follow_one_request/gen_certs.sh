#!/bin/bash
# Lab 6 test PKI: one CA and one multi-name server certificate (ECDSA P-256). Test-only keys, made fresh per lab.
set -euo pipefail
cd "$(dirname "$0")/certs"
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out ca.key 2>/dev/null
openssl req -x509 -new -key ca.key -sha256 -days 365 -subj "/CN=Lab 6 Test CA (CysecIn research)" -out ca.crt \
  -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign"
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out lab.key 2>/dev/null
SAN="DNS:bank.test,DNS:*.bank.test,DNS:*.edge.bank.test,DNS:*.inside.bank.test,DNS:*.data.bank.test,DNS:*.wan.bank.test,DNS:partner.test,DNS:*.partner.test,DNS:localhost,IP:127.0.0.1"
openssl req -new -key lab.key -subj "/CN=*.bank.test" -out lab.csr
openssl x509 -req -in lab.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 365 -sha256 -out lab.crt \
  -extfile <(printf "subjectAltName=%s\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=serverAuth,clientAuth\n" "$SAN") 2>/dev/null
cat lab.crt ca.crt > lab-chain.crt
cat lab.key lab.crt ca.crt > lab-key-chain.pem   # Kafka PEM keystore: key + chain
cat lab.crt lab.key > lab.pem                     # HAProxy: cert + key
chmod 644 *.crt *.pem *.key
rm -f lab.csr
openssl x509 -in lab.crt -noout -subject -ext subjectAltName | tr -s ' ' | head -3
