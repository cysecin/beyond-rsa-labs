#!/bin/bash
# Snort 3 over one capture with one rule set, inline (the dump DAQ writes only the packets Snort lets through).
# Usage: snort.sh <pcap> <rules> <outdir>
PCAP=$1; RULES=$2; OUT=$3; rm -rf "$OUT"; mkdir -p "$OUT"
docker run --rm --user 0:0 -v "$(realpath $(dirname $PCAP))":/pcap:ro -v "$(realpath $(dirname $RULES))":/rules:ro -v "$(realpath $OUT)":/out \
  --entrypoint /home/snorty/snort3/bin/snort mirror.gcr.io/ciscotalos/snort3:latest \
  -c /home/snorty/snort3/etc/snort/snort.lua -R /rules/$(basename $RULES) -r /pcap/$(basename $PCAP) -k none \
  -Q --daq dump --daq-var file=/out/inline-out.pcap -l /out \
  --lua "alert_json = { file = true, fields = 'timestamp pkt_num src_port dst_port sid action msg flowstart_time service' }" \
  -A alert_json > "$OUT/snort.out" 2>&1
