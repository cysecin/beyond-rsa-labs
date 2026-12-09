#!/bin/bash
# Suricata 8 and 7 over every phase A capture: detection only (site name seen?) and three IPS rule sets, simulated
# inline (--simulate-ips: the engine decides as it would inline, packet by packet).
cd "$(dirname "$0")/.."
for V in 8 7; do IMG=mirror.gcr.io/jasonish/suricata:$([ $V = 8 ] && echo latest || echo 7.0)
  for C in normal mtu1280 delay drop reorder; do
    for RS in see allow allow-fix block $([ $V = 8 ] && echo allow-hooks); do
      O=out/A/$C/suricata$V-$RS
      bash ids/suri.sh $IMG out/A/$C/flows.pcap ids/rules/suricata-$RS.rules $O $([ $RS != see ] && echo ips)
    done
  done
done
echo done
