#!/bin/sh
# Lab #3 client: OpenSSL 3.5 s_client against each server. Records bytes on the wire for the handshake, the size of
# each server handshake message, the signature the server used and the key exchange group.
set -u
OUT=/lab/out/handshake.csv
echo "port,cert_alg,client_sigalgs,verify,group,peer_sig_type,handshake_read_bytes,handshake_written_bytes,server_hello,enc_ext,certificate,certificate_verify,finished" > $OUT
run() { # $1 port $2 cert label $3 CA file $4 sigalgs (or "default")
  if [ "$4" = default ]; then SA=""; else SA="-sigalgs $4"; fi
  o=$(echo | timeout 10 openssl s_client -connect lab.test:$1 -servername lab.test -CAfile $3 $SA -msg 2>&1)
  echo "$o" > /lab/out/s_client_$1_$(echo $4 | tr ':' '+').txt
  rd=$(echo "$o" | sed -n 's/.*SSL handshake has read \([0-9]*\) bytes and written \([0-9]*\) bytes.*/\1/p')
  wr=$(echo "$o" | sed -n 's/.*SSL handshake has read \([0-9]*\) bytes and written \([0-9]*\) bytes.*/\2/p')
  vf=$(echo "$o" | sed -n 's/.*Verify return code: \([0-9]*\).*/\1/p' | tail -1)
  gr=$(echo "$o" | sed -n 's/.*Negotiated TLS1.3 group: \(.*\)/\1/p' | tail -1)
  ps=$(echo "$o" | sed -n 's/^Peer signature type: \(.*\)/\1/p' | tail -1)
  len() { echo "$o" | grep "^<<< TLS 1.3, Handshake \[length" | grep ", $1\$" | head -1 | sed 's/.*\[length \([0-9a-f]*\)\].*/\1/'; }
  h() { v=$(len "$1"); [ -n "$v" ] && printf '%d' 0x$v || printf ''; }
  echo "$1,$2,$4,$vf,$gr,$ps,$rd,$wr,$(h ServerHello),$(h EncryptedExtensions),$(h Certificate),$(h CertificateVerify),$(h Finished)" >> $OUT
}
run 8441 EC-P256   /lab/work/EC-P256/root.crt   default
run 8442 RSA-2048  /lab/work/RSA-2048/root.crt  default
run 8443 ML-DSA-44 /lab/work/ML-DSA-44/root.crt default
run 8444 ML-DSA-65 /lab/work/ML-DSA-65/root.crt default
run 8445 ML-DSA-87 /lab/work/ML-DSA-87/root.crt default
cat /lab/work/EC-P256/root.crt /lab/work/ML-DSA-65/root.crt > /tmp/both.crt
run 8450 dual /tmp/both.crt default
run 8450 dual /tmp/both.crt "ecdsa_secp256r1_sha256:rsa_pss_rsae_sha256:rsa_pkcs1_sha256"
run 8450 dual /tmp/both.crt "mldsa65"
# a client that cannot verify ML-DSA, against the ML-DSA-only server (what a browser without ML-DSA support does)
run 8444 ML-DSA-65 /lab/work/ML-DSA-65/root.crt "ecdsa_secp256r1_sha256:rsa_pss_rsae_sha256:rsa_pkcs1_sha256"
cat $OUT
