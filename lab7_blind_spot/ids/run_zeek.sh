#!/bin/bash
# Zeek over every phase A capture (passive): does ssl.log carry the site name for each connection?
cd "$(dirname "$0")/.."
for V in 9.0 8.0; do IMG=mirror.gcr.io/zeek/zeek:$([ $V = 9.0 ] && echo latest || echo $V)
  docker image inspect $IMG >/dev/null 2>&1 || continue
  for C in normal mtu1280 delay drop reorder; do
    O=out/A/$C/zeek$V; rm -rf $O; mkdir -p $O
    docker run --rm -v "$PWD/out/A/$C":/pcap:ro -v "$PWD/$O":/out -w /out --entrypoint zeek $IMG -C -r /pcap/flows.pcap \
      LogAscii::use_json=T > $O/zeek.out 2>&1
    docker run --rm --entrypoint zeek $IMG --version > $O/version.txt
  done
done
echo done
