#!/bin/bash
# Lab 7, live inline check: Suricata in IPS mode (NFQUEUE) on the client's own network path, allow-list rules as in
# Suricata issue 7476, then the two documented fixes. Does a drop decided on the first half of a ClientHello kill the
# connection? Own network (172.29.28.0/24) so phase B captures are untouched. Fetch timeout 4 s.
# Usage: bash runL.sh [8|7 ...]
set -u; cd "$(dirname "$0")"
VERS=${*:-8 7}; UP=172.29.28.10; CL=172.29.28.30
docker network inspect l7live >/dev/null 2>&1 || docker network create --subnet 172.29.28.0/24 -o com.docker.network.bridge.name=l7live l7live >/dev/null
docker rm -f l7l-up l7l-client l7l-ipt l7l-suri l7l-cap >/dev/null 2>&1
docker run -d --name l7l-up --net l7live --ip $UP -v $PWD/tools/lab7:/lab7:ro -v $PWD/certs:/certs:ro --entrypoint /lab7 alpine:3.22 upstream >/dev/null
docker run -d --name l7l-client --net l7live --ip $CL --cap-add NET_ADMIN --shm-size 64m \
  --add-host allowed.lab.test:$UP --add-host blocked.lab.test:$UP --add-host other.lab.test:$UP \
  -v $PWD:/lab:ro -v $PWD/certs:/certs:ro mcr.microsoft.com/playwright:v1.65.2-noble sleep infinity >/dev/null
docker run -d --name l7l-ipt --network container:l7l-client --cap-add NET_ADMIN --entrypoint sh nicolaka/netshoot -c \
  "iptables -A OUTPUT -p tcp -d $UP --dport 443 -j NFQUEUE --queue-num 0 --queue-bypass;
   iptables -A INPUT -p tcp -s $UP --sport 443 -j NFQUEUE --queue-num 0 --queue-bypass; iptables -S; sleep infinity" >/dev/null
sleep 2
python3 -I -c "import json; print(json.dumps([{'url':f'https://{n}.lab.test/','gap_ms':300} for n in ['allowed','blocked','other']]))" > out/L-browser.json
python3 -I -c "import json; print(json.dumps([{'url':f'https://{n}.lab.test/','gap_ms':300} for n in ['allowed','blocked','other'] for _ in range(2)]))" > out/L-chromium.json
for V in $VERS; do IMG=mirror.gcr.io/jasonish/suricata:$([ $V = 8 ] && echo latest || echo 7.0)
  for RS in ${RSETS:-allow allow-fix $([ $V = 8 ] && echo allow-hooks)}; do
    O=out/L/suricata$V-$RS; rm -rf $O; mkdir -p $O; chmod 777 $O
    docker rm -f l7l-suri >/dev/null 2>&1
    docker run -d --name l7l-suri --network container:l7l-client --cap-add NET_ADMIN --cap-add NET_RAW --cap-add SYS_NICE \
      -v $PWD/ids/rules:/rules:ro -v $PWD/$O:/out --entrypoint suricata $IMG -q 0 -S /rules/suricata-$RS.rules -l /out -k none \
      --set outputs.0.fast.enabled=no >/dev/null
    for i in $(seq 40); do grep -q 'Engine started' $O/suricata.log 2>/dev/null && break; docker logs l7l-suri 2>&1 | grep -q 'Engine started' && break; sleep 0.5; done
    docker run -d --name l7l-cap --net host --cap-add NET_ADMIN --cap-add NET_RAW -v $PWD/$O:/cap nicolaka/netshoot tcpdump -i l7live -s 0 -U -w /cap/flows.pcap tcp >/dev/null
    sleep 1; T=$O/tests.jsonl
    for PQ in on off; do
      docker exec -e GO_TIMEOUT=4s l7l-client sh /lab/gorun.sh $PQ 1 $UP 443 "" -- allowed blocked other >> $T
      docker run --rm -e CURL_MAX=4 --network container:l7l-client -v $PWD:/lab:ro -v $PWD/certs:/certs:ro --entrypoint sh curlimages/curl:latest /lab/curlrun.sh $PQ 1 $UP 443 "" -- allowed blocked other >> $T
      docker exec -e NAV_TIMEOUT=4000 -w /lab/browse l7l-client node browse.js firefox $PQ /lab/out/L-browser.json >> $T
    done
    docker exec -e NAV_TIMEOUT=4000 -w /lab/browse l7l-client node browse.js chromium on /lab/out/L-chromium.json >> $T
    sleep 1; docker stop l7l-cap >/dev/null; docker rm l7l-cap >/dev/null
    docker logs l7l-suri > $O/suricata.stdout 2>&1; docker stop -t 5 l7l-suri >/dev/null
    echo "suricata$V $RS: $(grep -c '"ok":true' $T) of $(wc -l < $T) fetches reached the site"
  done
done
docker rm -f l7l-suri l7l-ipt l7l-cap >/dev/null 2>&1
