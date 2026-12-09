#!/bin/bash
# Lab 7, phase C: old servers that are still in service, facing today's clients with post-quantum on and off:
# CentOS 7.9 (OpenSSL 1.0.2k, TLS 1.2 only), NGINX 1.18 on Debian 10 (OpenSSL 1.1.1d), Java 8 (Temurin 8u, JDK TLS).
# Own network (172.29.30.0/24). Conditions: normal, and the second ClientHello segment lost once (drop).
# Usage: bash runC.sh [conditions...]
set -u; cd "$(dirname "$0")"
CONDS=${*:-normal drop}; R=${R:-3}; CL=172.29.30.30
declare -A IP=([centos7]=172.29.30.11 [nginx118]=172.29.30.12 [java8]=172.29.30.13)
docker network inspect l7old >/dev/null 2>&1 || docker network create --subnet 172.29.30.0/24 -o com.docker.network.bridge.name=l7old l7old >/dev/null
docker rm -f l7o-centos7 l7o-nginx118 l7o-java8 l7o-client l7o-shaper l7o-cap >/dev/null 2>&1
docker run -d --name l7o-centos7 --net l7old --ip ${IP[centos7]} -v $PWD/old:/old:ro -v $PWD/certs:/certs:ro mirror.gcr.io/library/centos:7 python /old/py2_https.py >/dev/null
docker run -d --name l7o-nginx118 --net l7old --ip ${IP[nginx118]} -v $PWD/old/nginx118.conf:/etc/nginx/lab7.conf:ro -v $PWD/certs:/certs:ro --entrypoint nginx mirror.gcr.io/library/nginx:1.18 -c /etc/nginx/lab7.conf -g 'daemon off;' >/dev/null
docker run -d --name l7o-java8 --net l7old --ip ${IP[java8]} -v $PWD/old:/old:ro mirror.gcr.io/library/eclipse-temurin:8-jdk java -cp /old/j8 J8 >/dev/null
docker run -d --name l7o-client --net l7old --ip $CL --cap-add NET_ADMIN --shm-size 64m \
  --add-host centos7.lab.test:${IP[centos7]} --add-host nginx118.lab.test:${IP[nginx118]} --add-host java8.lab.test:${IP[java8]} \
  -v $PWD:/lab:ro -v $PWD/certs:/certs:ro mcr.microsoft.com/playwright:v1.65.2-noble sleep infinity >/dev/null
sleep 4
for C in $CONDS; do
  O=out/C/$C; rm -rf $O; mkdir -p $O
  docker rm -f l7o-shaper >/dev/null 2>&1
  docker run -d --name l7o-shaper --network container:l7o-client --cap-add NET_ADMIN -v $PWD:/lab:ro --entrypoint sh nicolaka/netshoot /lab/shaper.sh $C >/dev/null
  docker run -d --name l7o-cap --net host --cap-add NET_ADMIN --cap-add NET_RAW -v $PWD/$O:/cap nicolaka/netshoot tcpdump -i l7old -s 0 -U -w /cap/flows.pcap tcp >/dev/null
  sleep 2; T=$O/tests.jsonl; since=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  for PQ in on off; do
    for S in centos7 nginx118 java8; do
      docker exec l7o-client sh /lab/gorun.sh $PQ $R ${IP[$S]} 443 "" -- $S >> $T
      docker run --rm --network container:l7o-client -v $PWD:/lab:ro -v $PWD/certs:/certs:ro --entrypoint sh curlimages/curl:latest /lab/curlrun.sh $PQ $R ${IP[$S]} 443 "" -- $S >> $T
    done
    python3 -I -c "import json,sys; print(json.dumps([{'url':f'https://{n}.lab.test/','gap_ms':300} for n in ['centos7','nginx118','java8'] for _ in range(int(sys.argv[1]))]))" $R > $O/browser-tests.json
    docker exec -w /lab/browse l7o-client node browse.js firefox $PQ /lab/$O/browser-tests.json >> $T
  done
  docker exec -w /lab/browse l7o-client node browse.js chromium on /lab/$O/browser-tests.json >> $T
  sleep 1; docker stop l7o-cap >/dev/null; docker rm l7o-cap >/dev/null
  docker logs l7o-shaper > $O/shaper.log 2>&1
  for S in centos7 nginx118 java8; do docker logs --since $since l7o-$S > $O/server-$S.log 2>&1; done
  echo "$C: $(grep -c '"ok":true' $T) of $(wc -l < $T) fetches reached the site"
done
docker rm -f l7o-shaper >/dev/null 2>&1
