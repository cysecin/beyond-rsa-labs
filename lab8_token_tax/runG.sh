#!/bin/bash
# Phase G: passkeys and cookies, no network. G1: Chromium's built-in virtual authenticator (DevTools Protocol) makes
# and uses one passkey per algorithm (ES256, RS256, EdDSA, ML-DSA-44/65/87), then Node's own crypto (OpenSSL) checks
# each sign-in signature and rejects a changed message. G2: Chromium, Firefox and WebKit are given the identity
# provider's ID tokens (Phase E1) as one cookie each, and filler values around 4,096 bytes; does the cookie come back?
cd "$(dirname "$0")"
mkdir -p out/G
IMG=mcr.microsoft.com/playwright:v1.65.2-noble
docker run --rm --network none -v $PWD/browse:/b -v $PWD/out/G:/o -w /b $IMG node passkey8.js /o > out/G/passkey.jsonl
docker run --rm --network none -v $PWD/browse:/b -v $PWD/out/G:/o -w /b $IMG node passkeyverify.js /o > out/G/passkey_verify.csv
mkdir -p out/G/idtok && cp out/E/*.id_token.jwt out/G/idtok/
docker run --rm --network none -v $PWD/browse:/b -v $PWD/out/G:/o -w /b $IMG node cookie8.js /o/idtok > out/G/cookie.jsonl
echo PHASE_G_DONE
