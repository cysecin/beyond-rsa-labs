#!/usr/bin/env bash
# Lab 13 gateway test: two outside clients connect to the Istio gateway and fetch the page through the mesh.
# OpenSSL 3.0 (Ubuntu 24.04's, classical only) and OpenSSL 3.5 (Ubuntu 26.04's, offers X25519MLKEM768 by default).
# Usage: ./gwtest.sh <label>
L=$1; cd "$(dirname "$0")"; export KUBECONFIG=$PWD/kubeconfig; mkdir -p logs/$L
NP=$(kubectl -n gw get svc edge-istio -o jsonpath='{.spec.ports[?(@.port==443)].nodePort}')
for c in "u2404 mirror.gcr.io/library/ubuntu:24.04" "u2604 l10-u2604:latest"; do
  set -- $c
  docker run --rm --network host -v $PWD/certs:/certs:ro $2 sh -c "
    command -v openssl >/dev/null || { apt-get -qq update >/dev/null 2>&1; apt-get -qq install -y openssl >/dev/null 2>&1; }
    v=\$(openssl version | cut -d' ' -f1-2)
    out=\$(printf 'GET / HTTP/1.1\r\nHost: shop.lab13.test\r\nConnection: close\r\n\r\n' | timeout 10 openssl s_client -connect 172.19.0.3:$NP -servername shop.lab13.test -CAfile /certs/ca.crt -ign_eof 2>&1)
    g=\$(echo \"\$out\" | grep -E 'Negotiated TLS1.3 group|Server Temp Key|Peer Temp Key' | head -1 | sed 's/^ *//')
    st=\$(echo \"\$out\" | grep -m1 '^HTTP/' | tr -d '\r')
    err=\$(echo \"\$out\" | grep -m1 -iE 'alert|handshake failure|errno|error' | cut -c1-120)
    echo \"$1 | \$v | \${g:-no group} | \${st:-no HTTP answer} | \${err}\"
  "
done | tee logs/$L/gateway.txt
