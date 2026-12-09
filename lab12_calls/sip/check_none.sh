#!/bin/sh
for m in none tlsv1; do
printf '[transport-tls]\ntype=transport\nprotocol=tls\nbind=0.0.0.0:5062\ncert_file=/certs/sip.crt\npriv_key_file=/certs/sip.key\n' > /etc/asterisk/pjsip.conf
[ $m != none ] && echo "method=$m" >> /etc/asterisk/pjsip.conf
asterisk -f -U root > /tmp/a.log 2>&1 &
for i in $(seq 1 30); do sleep 1; asterisk -rx 'pjsip show transports' 2>/dev/null | grep -q transport-tls && break; done
echo "== method=$m"; asterisk -rx 'pjsip show transport transport-tls' 2>/dev/null | grep -iE "method|bind|protocol" | head -4
echo | timeout 5 openssl s_client -connect 127.0.0.1:5062 2>&1 | grep -E "^New|alert|error" | head -2
echo | timeout 5 openssl s_client -connect 127.0.0.1:5062 -tls1 -cipher 'DEFAULT@SECLEVEL=0' 2>&1 | grep -E "^New|alert|error" | head -2
grep -iE "tls|ssl|error" /tmp/a.log | grep -v "^ *$" | tail -3
asterisk -rx 'core stop now' >/dev/null 2>&1; sleep 2
done
