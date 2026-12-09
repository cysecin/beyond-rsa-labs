#!/bin/bash
# Run one Suricata version over one capture with one rule set. Usage: suri.sh <image> <pcap> <rules> <outdir> [ips]
IMG=$1; PCAP=$2; RULES=$3; OUT=$4; IPS=${5:-}
mkdir -p "$OUT"
docker run --rm -v "$(realpath $(dirname $PCAP))":/pcap:ro -v "$(realpath $(dirname $RULES))":/rules:ro -v "$(realpath $OUT)":/out \
  --entrypoint suricata $IMG -r /pcap/$(basename $PCAP) -S /rules/$(basename $RULES) -l /out -k none --runmode single \
  ${IPS:+--simulate-ips} \
  --set app-layer.protocols.tls.ja3-fingerprints=yes --set app-layer.protocols.tls.ja4-fingerprints=yes \
  --set outputs.0.fast.enabled=no --set outputs.1.eve-log.types.0.alert.tagged-packets=no \
  > "$OUT/suricata.out" 2>&1
