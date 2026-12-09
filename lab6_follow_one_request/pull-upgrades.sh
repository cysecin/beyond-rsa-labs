#!/bin/bash
# Lab 6 upgrades run: newer releases of the same products (Docker Hub images through mirror.gcr.io).
for i in keycloak/keycloak:latest apache/kafka:latest valkey/valkey:9 library/rabbitmq:latest library/kong:latest curlimages/curl:latest envoyproxy/envoy:v1.37-latest library/eclipse-temurin:25-jre trafficserver/trafficserver:latest; do
  if docker pull -q mirror.gcr.io/$i >/dev/null 2>&1; then docker tag mirror.gcr.io/$i ${i#library/}; echo "ok   $i"; else echo "FAIL $i"; fi
done
