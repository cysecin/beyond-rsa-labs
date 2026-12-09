#!/bin/bash
# Snort 3 over every phase A capture: detection only and two inline rule sets (allow list, block list).
cd "$(dirname "$0")/.."
for C in normal mtu1280 delay drop reorder; do
  for RS in see allow block; do bash ids/snort.sh out/A/$C/flows.pcap ids/rules/snort-$RS.rules out/A/$C/snort-$RS; done
done
echo done
