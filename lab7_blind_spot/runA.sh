#!/bin/bash
# Lab 7, phase A: every client straight to the site (no control in between), post-quantum on and off, under each
# network condition; one capture per condition. The captures feed the intrusion detection runs and the fingerprints.
# Usage: bash runA.sh [conditions...]   (default: normal mtu1280 delay drop reorder)
set -u; cd "$(dirname "$0")"
CONDS=${*:-normal mtu1280 delay drop reorder}
IP=172.29.27.20; R=${R:-3}; RC=${RC:-6}
docker rm -f l7-up l7-shaper l7-cap >/dev/null 2>&1
docker run -d --name l7-up --net lab7 --ip $IP -v $PWD/tools/lab7:/lab7:ro -v $PWD/certs:/certs:ro --entrypoint /lab7 alpine:3.22 upstream >/dev/null
for C in $CONDS; do
  O=out/A/$C; rm -rf $O; mkdir -p $O
  docker rm -f l7-shaper >/dev/null 2>&1
  docker run -d --name l7-shaper --network container:l7-client --cap-add NET_ADMIN -v $PWD:/lab:ro --entrypoint sh nicolaka/netshoot /lab/shaper.sh $C >/dev/null
  docker run -d --name l7-cap --net host --cap-add NET_ADMIN --cap-add NET_RAW -v $PWD/$O:/cap nicolaka/netshoot tcpdump -i l7br -s 0 -U -w /cap/flows.pcap "tcp port 443" >/dev/null
  sleep 2
  T=$O/tests.jsonl
  for PQ in on off; do
    docker exec l7-client sh /lab/gorun.sh $PQ $R $IP 443 "" -- allowed blocked other >> $T
    docker run --rm --network container:l7-client -v $PWD:/lab:ro -v $PWD/certs:/certs:ro --entrypoint sh curlimages/curl:latest /lab/curlrun.sh $PQ $R $IP 443 "" -- allowed blocked other >> $T
    python3 -I -c "import json,sys; print(json.dumps([{'url':f'https://{n}.lab.test/','gap_ms':300} for n in ['allowed','blocked','other'] for _ in range(int(sys.argv[1]))]))" $R > $O/browser-tests.json
    docker exec -w /lab/browse l7-client node browse.js firefox $PQ /lab/$O/browser-tests.json >> $T
  done
  python3 -I -c "import json,sys; print(json.dumps([{'url':f'https://{n}.lab.test/','gap_ms':300} for n in ['allowed','blocked','other'] for _ in range(int(sys.argv[1]))]))" $RC > $O/chromium-tests.json
  docker exec -w /lab/browse l7-client node browse.js chromium on /lab/$O/chromium-tests.json >> $T
  sleep 1; docker stop l7-cap >/dev/null; docker rm l7-cap >/dev/null
  docker logs l7-shaper > $O/shaper.log 2>&1
  echo "$C: $(grep -c '"ok":true' $T) of $(wc -l < $T) fetches ok; $(grep -c 'first segment' $O/shaper.log) two-segment hellos"
done
docker rm -f l7-shaper >/dev/null
