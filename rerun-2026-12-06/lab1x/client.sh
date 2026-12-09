#!/bin/sh
# Runs inside nginx:1.31.10 (OpenSSL 3.5) on the lab network: which key exchange each server picks. Usage: client.sh RUN [servers]
set -u
RUN=$1; W=/lab/work; O=/lab/out
SERVERS="${2:-nginx httpd haproxy envoy caddy node tomcat nginx130 haproxy34 node24}"
TC=$O/run-${RUN}_tls.csv
echo "run,server,client_offers,result,negotiated_group" > $TC
for s in $SERVERS; do
  for g in "*X25519MLKEM768:*X25519" "X25519MLKEM768" "X25519"; do
    out=$(echo | timeout 15 openssl s_client -connect srv-$s:8443 -servername lab -groups "$g" 2>&1)
    ng=$(printf '%s\n' "$out" | grep -m1 -E 'Negotiated TLS1.3 group|Peer Temp Key' | sed 's/.*: //; s/,.*//')
    proto=$(printf '%s\n' "$out" | grep -m1 -E '^ *Protocol *:' | sed 's/.*: //')
    if printf '%s\n' "$out" | grep -q '^New, TLSv1.3'; then res="handshake ok ($proto)"; else res="handshake failed"; ng=""; fi
    label="$g"; [ "$g" = "*X25519MLKEM768:*X25519" ] && label="browser-like: X25519MLKEM768 + X25519 key shares"
    echo "$RUN,$s,$label,$res,$ng" >> $TC
  done
done
