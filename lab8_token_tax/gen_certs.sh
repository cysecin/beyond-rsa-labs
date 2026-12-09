#!/bin/sh
# Lab 8 test certificates: one CA, one server certificate for every lab name (ECDSA P-256), and the lab tokens' keys.
# Run: docker run --rm -v "$PWD/certs:/c" -v "$PWD/gen_certs.sh:/g.sh:ro" nicolaka/netshoot sh /g.sh
set -e
cd /c
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout ca.key -out ca.crt -days 30 \
  -subj "/CN=Lab 8 test CA" -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign"
openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout srv.key -out srv.csr -subj "/CN=h2.lab8.test"
printf 'subjectAltName=DNS:*.lab8.test,DNS:lab8.test\nextendedKeyUsage=serverAuth\nbasicConstraints=CA:FALSE\n' > ext.cnf
openssl x509 -req -in srv.csr -CA ca.crt -CAkey ca.key -CAcreateserial -out srv.crt -days 30 -extfile ext.cnf
cat srv.crt srv.key > srv.pem
rm -f srv.csr ext.cnf ca.srl
chmod 644 *.key *.pem
openssl x509 -in srv.crt -noout -subject -ext subjectAltName
