#!/bin/bash
# Phase E1: sign in at the lab identity provider (Authelia, idp/start.sh) once per signing algorithm, through Chromium
# (authorization code with PKCE), save the ID and access tokens and the provider's JWKS, check every signature with
# lab8 verify (Go crypto/ecdsa and CIRCL), and copy the access tokens to tokens-idp/ for Phase E2 (runE.sh).
# The lab user's password comes from LAB8_PASS in your environment; it is not stored here.
cd "$(dirname "$0")"
: "${LAB8_PASS:?set LAB8_PASS to the lab user password}"
mkdir -p out/E tokens-idp
docker exec l8-client sh -c 'grep -q app.lab8.test /etc/hosts || echo "172.29.28.11	app.lab8.test" >> /etc/hosts'
for c in lab-es256 lab-ml-dsa-44 lab-ml-dsa-65 lab-ml-dsa-87; do
  docker exec -e LAB8_PASS -w /lab/browse l8-client node oidc8.js $c /out/E
done > out/E/signin.jsonl
(cd out/E && ../../tools/lab8 verify -jwks jwks.json *.jwt) > out/E/verify.csv
for a in es256:ES256 ml-dsa-44:ML-DSA-44 ml-dsa-65:ML-DSA-65 ml-dsa-87:ML-DSA-87; do
  cp out/E/lab-${a%%:*}.access_token.jwt tokens-idp/IDP-${a##*:}.jwt
done
