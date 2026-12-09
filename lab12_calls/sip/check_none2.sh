#!/bin/sh
# Asterisk PJSIP TLS transport with no method line: what a current client and a TLS 1.0 client get.
printf '[transport-tls]\ntype=transport\nprotocol=tls\nbind=0.0.0.0:5062\ncert_file=/certs/sip.crt\npriv_key_file=/certs/sip.key\n' > /etc/asterisk/pjsip.conf
asterisk -f -U root > /tmp/a.log 2>&1 &
for i in $(seq 1 30); do sleep 1; asterisk -rx 'pjsip show transports' 2>/dev/null | grep -q transport-tls && break; done
echo "== Asterisk $(asterisk -V | cut -d' ' -f2 | cut -d~ -f1), no method line: $(asterisk -rx 'pjsip show transport transport-tls' | grep -i ' method' | tr -s ' ')"
echo "-- OpenSSL $(openssl version | cut -d' ' -f2) client, defaults:"; echo | timeout 5 openssl s_client -connect 127.0.0.1:5062 -CAfile /certs/ca.crt 2>&1 | grep -E "^New|alert" | head -2
echo "-- same client forced to TLS 1.0 at security level 0:"; echo | timeout 5 openssl s_client -connect 127.0.0.1:5062 -CAfile /certs/ca.crt -tls1 -cipher 'DEFAULT@SECLEVEL=0' 2>&1 | grep -E "^New|Protocol *:" | head -2
asterisk -rx 'core stop now' >/dev/null 2>&1
