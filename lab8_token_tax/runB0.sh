#!/bin/bash
# Phase B0: what each server offers before any request: its HTTP/2 SETTINGS frame (header table size, header list
# size, ...) and its HTTP/3 SETTINGS (QPACK table capacity and blocked streams).
cd "$(dirname "$0")"
mkdir -p out/B
for s in nginx envoy haproxy caddy node; do
  docker exec l8-client /lab/tools/lab8 settings -addr $s.lab8.test:443 -sni $s.lab8.test -label $s
done > out/B/settings_h2.jsonl
for s in nginx envoy haproxy caddy; do
  docker exec l8-client /lab/tools/lab8 settings3 -addr $s.lab8.test:443 -sni $s.lab8.test -label $s
done > out/B/settings_h3.jsonl
