#!/bin/sh
# Lab #3 re-run client: OpenSSL 3.5.9 s_client (the nginx:1.31.10 image) against each server, 3 runs per line. Records
# the bytes on the wire for the handshake, the size of each server handshake message, the signature the server used and
# the key exchange group. The full s_client output of run 1 is kept in out/s_client/.
set -u
OUT=/lab/out/handshake.csv; mkdir -p /lab/out/s_client
echo "run,port,cert_chain,client_sigalgs,verify,group,peer_sig_type,handshake_read_bytes,handshake_written_bytes,server_hello,enc_ext,certificate,certificate_verify,finished" > $OUT
run() { # $1 run $2 port $3 label $4 CA file $5 sigalgs (or "default")
  if [ "$5" = default ]; then SA=""; else SA="-sigalgs $5"; fi
  o=$(echo | timeout 10 openssl s_client -connect lab.test:$2 -servername lab.test -CAfile $4 $SA -msg 2>&1)
  [ "$1" = 1 ] && echo "$o" > /lab/out/s_client/$2_$(echo $5 | tr ':' '+').txt
  rd=$(echo "$o" | sed -n 's/.*SSL handshake has read \([0-9]*\) bytes and written \([0-9]*\) bytes.*/\1/p')
  wr=$(echo "$o" | sed -n 's/.*SSL handshake has read \([0-9]*\) bytes and written \([0-9]*\) bytes.*/\2/p')
  vf=$(echo "$o" | sed -n 's/.*Verify return code: \([0-9]*\).*/\1/p' | tail -1)
  gr=$(echo "$o" | sed -n 's/.*Negotiated TLS1.3 group: \(.*\)/\1/p' | tail -1)
  ps=$(echo "$o" | sed -n 's/^Peer signature type: \(.*\)/\1/p' | tail -1)
  len() { echo "$o" | grep "^<<< TLS 1.3, Handshake \[length" | grep ", $1\$" | head -1 | sed 's/.*\[length \([0-9a-f]*\)\].*/\1/'; }
  h() { v=$(len "$1"); [ -n "$v" ] && printf '%d' 0x$v || printf ''; }
  echo "$1,$2,$3,$5,$vf,$gr,$ps,$rd,$wr,$(h ServerHello),$(h EncryptedExtensions),$(h Certificate),$(h CertificateVerify),$(h Finished)" >> $OUT
}
cat /lab/work/EC-P256/root.crt /lab/work/ML-DSA-65/root.crt > /tmp/both256.crt
cat /lab/work/EC-P384CA/root.crt /lab/work/ML-DSA-65/root.crt > /tmp/both384.crt
CL="ecdsa_secp256r1_sha256:rsa_pss_rsae_sha256:rsa_pkcs1_sha256"   # a client that cannot verify ML-DSA
for i in 1 2 3; do
  run $i 8441 EC-P256       /lab/work/EC-P256/root.crt   default
  run $i 8461 EC-P384CA     /lab/work/EC-P384CA/root.crt default
  run $i 8442 RSA-2048      /lab/work/RSA-2048/root.crt  default
  run $i 8443 ML-DSA-44     /lab/work/ML-DSA-44/root.crt default
  run $i 8444 ML-DSA-65     /lab/work/ML-DSA-65/root.crt default
  run $i 8445 ML-DSA-87     /lab/work/ML-DSA-87/root.crt default
  run $i 8444 ML-DSA-65     /lab/work/ML-DSA-65/root.crt "$CL"
  run $i 8450 dual-P256     /tmp/both256.crt default
  run $i 8450 dual-P256     /tmp/both256.crt "$CL"
  run $i 8470 dual          /tmp/both384.crt default
  run $i 8470 dual          /tmp/both384.crt "$CL"
  run $i 8470 dual          /tmp/both384.crt mldsa65
  run $i 8471 dual-order    /tmp/both384.crt default
  run $i 8471 dual-order    /tmp/both384.crt "$CL"
  run $i 8471 dual-order    /tmp/both384.crt mldsa65
  run $i 8472 dual-listonly /tmp/both384.crt default
  run $i 8473 dual-4algs    /tmp/both384.crt default
  run $i 8473 dual-4algs    /tmp/both384.crt mldsa65
done
cat $OUT
