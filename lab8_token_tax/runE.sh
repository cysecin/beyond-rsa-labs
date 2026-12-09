#!/bin/bash
# Phase E2: the identity provider's own JWT access tokens (Authelia, ES256 and ML-DSA-44/65/87) in the Phase A test:
# Chromium, curl and Go, 100 calls each, against h2srv at its second address (h2b.lab8.test).
cd "$(dirname "$0")"
export SRV_IP=172.29.28.20 SRV_NAME=h2b.lab8.test SRV_CT=l8-h2b TOKDIR=/lab/tokens-idp
for C in chromium curl go firefox; do
  for T in IDP-ES256 IDP-ML-DSA-44 IDP-ML-DSA-65 IDP-ML-DSA-87; do ./runone2.sh E $C $T 100 seq 4096; done
done
echo PHASE_E_DONE
