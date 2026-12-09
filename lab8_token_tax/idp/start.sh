#!/bin/bash
# Starts Authelia at auth.lab8.test (172.29.28.18) with the lab keys and secrets.
cd "$(dirname "$0")"
docker rm -f l8-auth >/dev/null 2>&1
docker run -d --name l8-auth --net lab8 --ip 172.29.28.18 \
  -v $PWD/config:/config:ro -v $PWD/keys:/keys:ro -v $PWD/secrets:/secrets:ro -v $(cd .. && pwd)/certs:/certs:ro \
  --tmpfs /data -e X_AUTHELIA_CONFIG_FILTERS=template \
  -e AUTHELIA_IDENTITY_PROVIDERS_OIDC_HMAC_SECRET_FILE=/secrets/hmac -e AUTHELIA_SESSION_SECRET_FILE=/secrets/session \
  -e AUTHELIA_STORAGE_ENCRYPTION_KEY_FILE=/secrets/storage \
  -e AUTHELIA_IDENTITY_VALIDATION_RESET_PASSWORD_JWT_SECRET_FILE=/secrets/jwt \
  authelia/authelia:4.39 authelia --config /config/configuration.yml >/dev/null
