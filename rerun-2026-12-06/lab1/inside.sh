#!/bin/sh
# Runs inside nginx:1.31.10 (Debian 13, OpenSSL 3.5.9). Writes everything to /lab/out.
set -eu
O=/lab/out; mkdir -p $O; cd $O
openssl version > openssl_version.txt; nginx -v 2> nginx_version.txt
b64u() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
# A plain OIDC-style ID token claim set (fixed, published with the lab so anyone can reproduce the sizes).
PAYLOAD='{"iss":"https://login.example.com","sub":"248289761001","aud":"s6BhdRkqt3","nonce":"n-0S6_WzA2Mj","exp":1796256000,"iat":1796252400,"auth_time":1796252390,"email":"jane.doe@example.com","email_verified":true,"name":"Jane Doe","groups":["finance","approvers"],"amr":["pwd","mfa"]}'
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout srv.key -out srv.crt -days 30 -subj /CN=lab 2>/dev/null
nginx -c /lab/nginx-8k.conf; nginx -c /lab/nginx-16k.conf -g "pid /run/n16.pid;"
sleep 1
echo "alg,openssl_alg,signature_bytes,jwt_bytes,authorization_header_bytes,nginx_default_8k_status,nginx_16k_status" > jwt_results.csv
for spec in "ES256:EC" "ML-DSA-44:ML-DSA-44" "ML-DSA-65:ML-DSA-65" "ML-DSA-87:ML-DSA-87" "SLH-DSA-SHA2-128f:SLH-DSA-SHA2-128f" "SLH-DSA-SHA2-128s:SLH-DSA-SHA2-128s" "SLH-DSA-SHA2-192s:SLH-DSA-SHA2-192s" "SLH-DSA-SHA2-256f:SLH-DSA-SHA2-256f"; do
  alg=${spec%%:*}; oalg=${spec#*:}
  if [ "$oalg" = EC ]; then openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out k.pem 2>/dev/null
  else openssl genpkey -algorithm "$oalg" -out k.pem 2>/dev/null; fi
  H=$(printf '{"alg":"%s","typ":"JWT","kid":"lab-2026-12"}' "$alg" | b64u); P=$(printf '%s' "$PAYLOAD" | b64u)
  printf '%s.%s' "$H" "$P" > in.txt
  if [ "$oalg" = EC ]; then openssl dgst -sha256 -sign k.pem -out sig.bin in.txt   # DER; JWS uses 64-byte r||s
       SIGLEN=64; S=$(head -c 64 /dev/urandom | b64u)   # size-exact stand-in for the raw 64-byte ES256 signature
  else openssl pkeyutl -sign -inkey k.pem -rawin -in in.txt -out sig.bin; SIGLEN=$(wc -c < sig.bin); S=$(b64u < sig.bin)
       openssl pkeyutl -verify -inkey k.pem -rawin -in in.txt -sigfile sig.bin >/dev/null; fi
  JWT="$H.$P.$S"; printf '%s' "$JWT" > "jwt_$alg.txt"
  HDR="Authorization: Bearer $JWT"
  s8=$(curl -s -o /dev/null -w '%{http_code}' -H "$HDR" http://127.0.0.1:8080/api)
  s16=$(curl -s -o /dev/null -w '%{http_code}' -H "$HDR" http://127.0.0.1:8081/api)
  echo "$alg,$oalg,$SIGLEN,${#JWT},$(( ${#HDR} + 2 )),$s8,$s16" >> jwt_results.csv
done
# What a client actually sees when the header is too big (status line + body title).
curl -s -i -H "Authorization: Bearer $(cat jwt_SLH-DSA-SHA2-128s.txt)" http://127.0.0.1:8080/api | head -12 > rejection_response.txt
# Same token as a cookie (the common SSO pattern).
echo "ML-DSA-65 token x2 in Cookie: $(curl -s -o /dev/null -w '%{http_code}' -H "Cookie: id_token=$(cat jwt_ML-DSA-65.txt); access_token=$(cat jwt_ML-DSA-65.txt)" http://127.0.0.1:8080/api)" > cookie_results.txt
echo "ML-DSA-87 token x2 in Cookie: $(curl -s -o /dev/null -w '%{http_code}' -H "Cookie: id_token=$(cat jwt_ML-DSA-87.txt); access_token=$(cat jwt_ML-DSA-87.txt)" http://127.0.0.1:8080/api)" >> cookie_results.txt

# ---- ClientHello size: classical vs hybrid ----
echo "groups_offered,negotiated_group,clienthello_bytes,clienthello_tls_record_bytes,clienthello_tcp_segments_mtu1500,clienthello_tcp_segments_mtu1280,serverhello_bytes" > clienthello_results.csv
for g in X25519 X25519MLKEM768 "X25519MLKEM768:X25519"; do
  out=$(echo | openssl s_client -connect 127.0.0.1:8443 -servername lab -groups "$g" -msg 2>&1 || true)
  ch=$(printf '%d' 0x$(echo "$out" | grep -m1 'ClientHello' | sed -E 's/.*length ([0-9a-f]+).*/\1/'))
  sh=$(printf '%d' 0x$(echo "$out" | grep -m1 'ServerHello' | sed -E 's/.*length ([0-9a-f]+).*/\1/'))
  ng=$(echo "$out" | grep -m1 -iE 'Negotiated TLS1.3 group|Peer Temp Key|Server Temp Key' | sed -E 's/.*: //; s/,.*//')
  rec=$((ch + 5))   # handshake message (header included) + 5-byte TLS record header
  # MSS = MTU - 40 (IPv4 20 + TCP 20, no options); segments = ceil(record / MSS)
  echo "$g,$ng,$ch,$rec,$(( (rec + 1459) / 1460 )),$(( (rec + 1239) / 1240 )),$sh" >> clienthello_results.csv
done
rm -f k.pem in.txt sig.bin jwt_*.txt srv.key srv.crt
