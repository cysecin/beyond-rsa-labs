#!/bin/sh
# Lab 7 test certificates: one CA, one upstream certificate for every lab site name (ECDSA P-256, as most sites use).
# Run: docker run --rm -v "$PWD/certs:/c" -v "$PWD/gen_certs.sh:/g.sh:ro" nicolaka/netshoot sh /g.sh
set -e
cd /c
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout ca.key -out ca.crt -days 30 \
  -subj "/CN=Lab 7 test CA" -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign"
openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout upstream.key -out upstream.csr -subj "/CN=allowed.lab.test"
printf 'subjectAltName=DNS:allowed.lab.test,DNS:blocked.lab.test,DNS:other.lab.test,DNS:*.lab.test\nextendedKeyUsage=serverAuth\nbasicConstraints=CA:FALSE\n' > ext.cnf
openssl x509 -req -in upstream.csr -CA ca.crt -CAkey ca.key -CAcreateserial -out upstream.crt -days 30 -extfile ext.cnf
cat upstream.crt upstream.key > upstream.pem
rm -f upstream.csr ext.cnf ca.srl
openssl x509 -in upstream.crt -noout -subject -ext subjectAltName
