#!/bin/bash
# Pull Lab 6 images: try the source given, tag it with the plain name. One line per image in pull.log.
L=$HOME/work/lab6/logs/pull.log
try() { # $1 = local name, rest = sources to try
  local name=$1; shift
  if docker image inspect "$name" >/dev/null 2>&1; then echo "HAVE $name" >>$L; return; fi
  for src in "$@"; do
    if timeout 900 docker pull -q "$src" >/dev/null 2>>$HOME/work/lab6/logs/pull.err; then
      [ "$src" != "$name" ] && docker tag "$src" "$name"
      echo "OK   $name <- $src" >>$L; return
    fi
  done
  echo "FAIL $name" >>$L
}
try keycloak/keycloak:26.4 mirror.gcr.io/keycloak/keycloak:26.4 mirror.gcr.io/keycloak/keycloak:latest
try authelia/authelia:4.39 ghcr.io/authelia/authelia:4.39 mirror.gcr.io/authelia/authelia:4.39
try postgres:18 mirror.gcr.io/library/postgres:18
try valkey/valkey:8 mirror.gcr.io/valkey/valkey:8
try apache/kafka:4.1.0 mirror.gcr.io/apache/kafka:4.1.0 mirror.gcr.io/apache/kafka:latest
try rabbitmq:4 mirror.gcr.io/library/rabbitmq:4
try kong:3.9 mirror.gcr.io/library/kong:3.9 mirror.gcr.io/kong/kong-gateway:3.9
try nicolaka/netshoot:latest mirror.gcr.io/nicolaka/netshoot:latest
try golang:1.27 mirror.gcr.io/library/golang:1.27 mirror.gcr.io/library/golang:1.26
try boky/postfix:latest mirror.gcr.io/boky/postfix:latest
try linuxserver/openssh-server:latest ghcr.io/linuxserver/openssh-server:latest
try strongx509/strongswan:latest mirror.gcr.io/strongx509/strongswan:latest
try linuxserver/wireguard:latest ghcr.io/linuxserver/wireguard:latest
try trafficserver/trafficserver:latest mirror.gcr.io/trafficserver/trafficserver:latest
try mcr.microsoft.com/playwright:v1.65.2-noble mcr.microsoft.com/playwright:v1.65.2-noble
try mcr.microsoft.com/dotnet/sdk:10.0 mcr.microsoft.com/dotnet/sdk:10.0
echo DONE >>$L
