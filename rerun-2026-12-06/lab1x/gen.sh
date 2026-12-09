#!/bin/sh
# Runs inside nginx:1.31.10 (Debian 13, OpenSSL 3.5). Makes the test tokens and a throwaway certificate in /lab/work.
# Same claim set and method as Lab #1, so the sizes match it byte for byte.
set -eu
W=/lab/work; mkdir -p $W; cd $W
b64u() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
PAYLOAD='{"iss":"https://login.example.com","sub":"248289761001","aud":"s6BhdRkqt3","nonce":"n-0S6_WzA2Mj","exp":1796256000,"iat":1796252400,"auth_time":1796252390,"email":"jane.doe@example.com","email_verified":true,"name":"Jane Doe","groups":["finance","approvers"],"amr":["pwd","mfa"]}'
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout srv.key -out srv.crt -days 30 -subj /CN=lab 2>/dev/null
cat srv.crt srv.key > srv.pem; chmod 644 srv.key srv.crt srv.pem
echo "alg,signature_bytes,jwt_bytes" > /lab/out/tokens.csv
for spec in "ES256:EC" "ML-DSA-44:ML-DSA-44" "ML-DSA-65:ML-DSA-65" "ML-DSA-87:ML-DSA-87" "SLH-DSA-SHA2-128s:SLH-DSA-SHA2-128s" "SLH-DSA-SHA2-128f:SLH-DSA-SHA2-128f" "SLH-DSA-SHA2-192s:SLH-DSA-SHA2-192s" "SLH-DSA-SHA2-256f:SLH-DSA-SHA2-256f"; do
  alg=${spec%%:*}; oalg=${spec#*:}
  if [ "$oalg" = EC ]; then openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out k.pem 2>/dev/null
  else openssl genpkey -algorithm "$oalg" -out k.pem 2>/dev/null; fi
  H=$(printf '{"alg":"%s","typ":"JWT","kid":"lab-2026-12"}' "$alg" | b64u); P=$(printf '%s' "$PAYLOAD" | b64u)
  printf '%s.%s' "$H" "$P" > in.txt
  if [ "$oalg" = EC ]; then SIGLEN=64; S=$(head -c 64 /dev/urandom | b64u)   # size-exact stand-in for the raw 64-byte ES256 signature
  else openssl pkeyutl -sign -inkey k.pem -rawin -in in.txt -out sig.bin; SIGLEN=$(wc -c < sig.bin); S=$(b64u < sig.bin)
       openssl pkeyutl -verify -inkey k.pem -rawin -in in.txt -sigfile sig.bin >/dev/null; fi
  JWT="$H.$P.$S"; printf '%s' "$JWT" > "jwt_$alg.txt"
  echo "$alg,$SIGLEN,${#JWT}" >> /lab/out/tokens.csv
done
rm -f k.pem in.txt sig.bin
