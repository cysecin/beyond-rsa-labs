#!/bin/bash
# Lab 6 hospital path: test-only certificates from the Lab 6 test CA (../certs). One ECDSA P-256 certificate covers
# every hospital host name; SQL Server on Linux wants an RSA key, so it gets its own RSA-2048 certificate.
set -euo pipefail
cd "$(dirname "$0")/certs"
CA=../../certs
cp $CA/ca.crt ca.crt
SAN="DNS:hospital.test,DNS:*.hospital.test,DNS:*.clinic.hospital.test,DNS:*.apps.hospital.test,DNS:*.data.hospital.test,DNS:*.devices.hospital.test,DNS:*.wan.hospital.test,DNS:localhost,IP:127.0.0.1"
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out hospital.key 2>/dev/null
openssl req -new -key hospital.key -subj "/CN=*.hospital.test" -out hospital.csr
openssl x509 -req -in hospital.csr -CA $CA/ca.crt -CAkey $CA/ca.key -CAcreateserial -days 365 -sha256 -out hospital.crt \
  -extfile <(printf "subjectAltName=%s\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=serverAuth,clientAuth\n" "$SAN") 2>/dev/null
cat hospital.crt ca.crt > hospital-chain.crt
cat hospital.crt hospital.key > hospital.pem                 # Orthanc HTTPS: certificate + key in one file
openssl pkcs8 -topk8 -nocrypt -in hospital.key -out hospital-pk8.key   # Java and .NET like PKCS#8
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out sql.key 2>/dev/null
openssl req -new -key sql.key -subj "/CN=sql.data.hospital.test" -out sql.csr
openssl x509 -req -in sql.csr -CA $CA/ca.crt -CAkey $CA/ca.key -CAcreateserial -days 365 -sha256 -out sql.crt \
  -extfile <(printf "subjectAltName=DNS:sql.data.hospital.test,DNS:sql\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\n") 2>/dev/null
# Java (Mirth's HTTP sender) trusts what is in a trust store: put the test CA in one (test-only store password).
rm -f trust.p12
docker run --rm -v "$PWD:/c" --entrypoint keytool mcr.microsoft.com/openjdk/jdk:25-ubuntu -importcert -noprompt \
  -alias lab6-ca -file /c/ca.crt -keystore /c/trust.p12 -storetype PKCS12 -storepass lab6-trust >/dev/null
rm -f *.csr; chmod 644 *
openssl x509 -in hospital.crt -noout -subject -ext subjectAltName | tr -s ' ' | head -3
