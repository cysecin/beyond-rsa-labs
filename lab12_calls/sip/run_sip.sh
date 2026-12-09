#!/bin/sh
# Lab 12 SIP over TLS, inside the Ubuntu 26.04 image (OpenSSL 3.5.5). Prints one line per server setting.
probe() { # $1 label, $2 port
  out=$(echo | timeout 8 openssl s_client -connect 127.0.0.1:$2 -CAfile /certs/ca.crt -servername sip.lab12.test 2>&1)
  g=$(echo "$out" | grep -E "Negotiated TLS1.3 group|Peer Temp Key|Server Temp Key" | head -1 | sed 's/^ *//')
  p=$(echo "$out" | grep -m1 -E "^New, " | sed 's/^New, //')
  echo "$1 | ${p:-no handshake} | ${g:-no group}"
}
# Kamailio with the shipped tls.cfg (method = TLSv1.2+), our certificate
sed -e 's#/etc/kamailio/kamailio-selfsigned.key#/certs/sip.key#' -e 's#/etc/kamailio/kamailio-selfsigned.pem#/certs/sip.crt#' /etc/kamailio/tls.cfg > /tmp/kamailio-tls.cfg
kamailio -f /lab/sip/kamailio.cfg -P /tmp/k.pid -Y /tmp >/tmp/kamailio.log 2>&1 &
sleep 4
probe "Kamailio $(kamailio -v | head -1 | cut -d' ' -f3), shipped tls.cfg (method = TLSv1.2+)" 5061
kill $(cat /tmp/k.pid) 2>/dev/null
# Asterisk PJSIP transport: no method line, then the method lines people copy
for m in none tlsv1 tlsv1_2 tlsv1_3 sslv23; do
  { printf '[transport-tls]\ntype=transport\nprotocol=tls\nbind=0.0.0.0:5062\ncert_file=/certs/sip.crt\npriv_key_file=/certs/sip.key\n'
    [ $m != none ] && printf 'method=%s\n' $m; } > /etc/asterisk/pjsip.conf
  asterisk -f -U root > /tmp/asterisk-$m.log 2>&1 &
  for i in $(seq 1 30); do sleep 1; asterisk -rx 'pjsip show transports' 2>/dev/null | grep -q transport-tls && break; done
  probe "Asterisk $(asterisk -V | cut -d' ' -f2 | cut -d~ -f1), PJSIP method=$m" 5062
  asterisk -rx 'core stop now' >/dev/null 2>&1; sleep 2
done
# sslv23 (OpenSSL's "negotiate" method) once more, against a client limited to TLS 1.2 (as older phones are)
printf '[transport-tls]\ntype=transport\nprotocol=tls\nbind=0.0.0.0:5062\ncert_file=/certs/sip.crt\npriv_key_file=/certs/sip.key\nmethod=sslv23\n' > /etc/asterisk/pjsip.conf
asterisk -f -U root > /tmp/asterisk-sslv23b.log 2>&1 &
for i in $(seq 1 30); do sleep 1; asterisk -rx 'pjsip show transports' 2>/dev/null | grep -q transport-tls && break; done
out=$(echo | timeout 8 openssl s_client -connect 127.0.0.1:5062 -CAfile /certs/ca.crt -tls1_2 2>&1)
echo "Asterisk, PJSIP method=sslv23, client limited to TLS 1.2 | $(echo "$out" | grep -m1 '^New, ' | sed 's/^New, //') | $(echo "$out" | grep -m1 'Temp Key' | sed 's/^ *//')"
asterisk -rx 'core stop now' >/dev/null 2>&1
