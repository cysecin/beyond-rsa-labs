#!/bin/sh
# Runs inside nginx:1.31.10 (OpenSSL 3.5) on the lab network: the same three client offers as client.sh.
set -u
O=/lts/out/run-D2_tls.csv; echo "distro,server,client_offers,result,negotiated_group" > $O
for d in $DISTROS; do for sp in nginx:8443 apache:9443; do s=${sp%%:*}; p=${sp#*:}
  for g in "*X25519MLKEM768:*X25519" "X25519MLKEM768" "X25519"; do
    out=$(echo | timeout 15 openssl s_client -connect lts-$d:$p -servername lab -groups "$g" 2>&1)
    ng=$(printf '%s\n' "$out" | grep -m1 -E 'Negotiated TLS1.3 group|Peer Temp Key' | sed 's/.*: //; s/,.*//')
    proto=$(printf '%s\n' "$out" | grep -m1 -E '^ *Protocol *:' | sed 's/.*: //')
    if printf '%s\n' "$out" | grep -q '^New, TLSv1.3'; then res="handshake ok ($proto)"; else res="handshake failed"; ng=""; fi
    label="$g"; [ "$g" = "*X25519MLKEM768:*X25519" ] && label="browser-like: X25519MLKEM768 + X25519 key shares"
    echo "$d,$s,$label,$res,$ng" >> $O
  done; done; done
