#!/bin/sh
# Lab 11: test certificates for the RADIUS server and the client, one root, intermediate, server and client
# certificate per signature algorithm (the same algorithms as Lab 3). Runs in the FreeRADIUS image (OpenSSL 3.5.5).
# Usage: docker run --rm -v "$PWD/certs:/c" -v "$PWD/gen_certs.sh:/g.sh:ro" --entrypoint sh <freeradius image> /g.sh
set -eu
cd /c
printf 'basicConstraints=critical,CA:TRUE\nkeyUsage=critical,keyCertSign,cRLSign\nsubjectKeyIdentifier=hash\n' > ca.ext
printf 'basicConstraints=critical,CA:TRUE,pathlen:0\nkeyUsage=critical,keyCertSign,cRLSign\nsubjectKeyIdentifier=hash\nauthorityKeyIdentifier=keyid\n' > int.ext
printf 'basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=serverAuth\nsubjectAltName=DNS:radius.lab.test\nsubjectKeyIdentifier=hash\nauthorityKeyIdentifier=keyid\n' > server.ext
printf 'basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=clientAuth\nsubjectKeyIdentifier=hash\nauthorityKeyIdentifier=keyid\n' > client.ext
key() { case "$1" in
  EC-P256) openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$2" ;;
  RSA-2048) openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$2" ;;
  *) openssl genpkey -algorithm "$1" -out "$2" ;;
esac 2>/dev/null; }
echo "alg,root,intermediate,server,client,server_chain_sent,client_chain_sent" > sizes.csv
for A in EC-P256 RSA-2048 ML-DSA-44 ML-DSA-65 ML-DSA-87 SLH-DSA-SHA2-128s; do
  mkdir -p $A; cd $A
  for k in root int server client; do key $A $k.key; done
  openssl req -x509 -new -key root.key -subj "/O=CysecIn Lab/CN=Lab 11 Root $A" -days 60 -extensions v3 \
    -config /dev/null -out root.crt 2>/dev/null || \
    openssl req -x509 -new -key root.key -subj "/O=CysecIn Lab/CN=Lab 11 Root $A" -days 60 -out root.crt
  openssl req -new -key int.key -subj "/O=CysecIn Lab/CN=Lab 11 Intermediate $A" -out int.csr
  openssl x509 -req -in int.csr -CA root.crt -CAkey root.key -CAcreateserial -days 60 -extfile ../int.ext -out int.crt 2>/dev/null
  openssl req -new -key server.key -subj "/O=CysecIn Lab/CN=radius.lab.test" -out server.csr
  openssl x509 -req -in server.csr -CA int.crt -CAkey int.key -CAcreateserial -days 60 -extfile ../server.ext -out server.crt 2>/dev/null
  openssl req -new -key client.key -subj "/O=CysecIn Lab/CN=alice" -out client.csr
  openssl x509 -req -in client.csr -CA int.crt -CAkey int.key -CAcreateserial -days 60 -extfile ../client.ext -out client.crt 2>/dev/null
  openssl verify -CAfile root.crt -untrusted int.crt server.crt client.crt >/dev/null
  cat server.crt int.crt > server-chain.pem; cat client.crt int.crt > client-chain.pem
  d() { openssl x509 -in "$1" -outform DER | wc -c; }
  r=$(d root.crt); i=$(d int.crt); s=$(d server.crt); c=$(d client.crt)
  echo "$A,$r,$i,$s,$c,$((s+i)),$((c+i))" >> ../sizes.csv
  rm -f *.csr *.srl; chmod 644 *.key; cd ..
done
cat sizes.csv
