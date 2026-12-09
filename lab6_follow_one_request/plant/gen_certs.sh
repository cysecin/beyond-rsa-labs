#!/bin/bash
# Lab 6 plant path: test-only certificates from the Lab 6 test CA (../certs). ECDSA P-256 for TLS, and RSA-2048 for
# OPC UA, whose security policies (Basic256Sha256 and the rest) are RSA-only and want the application URI in the SAN.
set -euo pipefail
cd "$(dirname "$0")/certs"
CA=../../certs
cp $CA/ca.crt ca.crt
SAN="DNS:plant.test,DNS:*.plant.test,DNS:*.field.plant.test,DNS:*.control.plant.test,DNS:*.ops.plant.test,DNS:*.wan.plant.test,DNS:localhost,IP:127.0.0.1"
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out plant.key 2>/dev/null
openssl req -new -key plant.key -subj "/CN=*.plant.test" -out plant.csr
openssl x509 -req -in plant.csr -CA $CA/ca.crt -CAkey $CA/ca.key -CAcreateserial -days 365 -sha256 -out plant.crt \
  -extfile <(printf "subjectAltName=%s\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=serverAuth,clientAuth\n" "$SAN") 2>/dev/null
cat plant.crt ca.crt > plant-chain.crt
cat plant.crt plant.key > plant.pem          # HAProxy: cert + key
for who in plc scada; do                     # OPC UA application instance certificates
  openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out opcua-$who.key 2>/dev/null
  openssl req -new -key opcua-$who.key -subj "/CN=$who OPC UA (Lab 6 plant)" -out opcua-$who.csr
  openssl x509 -req -in opcua-$who.csr -CA $CA/ca.crt -CAkey $CA/ca.key -CAcreateserial -days 365 -sha256 -out opcua-$who.crt \
    -extfile <(printf "subjectAltName=URI:urn:plant:%s,DNS:%s.wan.plant.test,DNS:%s.field.plant.test\nkeyUsage=critical,digitalSignature,nonRepudiation,keyEncipherment,dataEncipherment\nextendedKeyUsage=serverAuth,clientAuth\nbasicConstraints=CA:FALSE\n" $who $who $who) 2>/dev/null
  openssl x509 -in opcua-$who.crt -outform DER -out opcua-$who.der
done
rm -f *.csr; chmod 644 *
openssl x509 -in plant.crt -noout -subject -ext subjectAltName | tr -s ' ' | head -3
