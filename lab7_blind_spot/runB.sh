#!/bin/bash
# Lab 7, phase B: one control at a time between the clients and the site (control 172.29.27.20, site .10), allow
# list on port 8441 and block list on 8442, every client, post-quantum on and off, under each network condition.
# Usage: bash runB.sh <control> [conditions...]
#   controls: nginx-1.29 nginx-1.24 haproxy-3.2 haproxy-2.8 envoy-1.37 envoy-1.36 traefik-3.6 traefik-2.11 squid-7.7 squid-6.14
set -u; cd "$(dirname "$0")"
CTL=$1; shift; CONDS=${*:-normal mtu1280 delay drop reorder}
CIP=172.29.27.20; SIP=172.29.27.10; R=${R:-2}; RC=${RC:-4}; M=$PWD/controls
docker rm -f l7-up l7-ctl l7-ctl-nat l7-shaper l7-cap >/dev/null 2>&1
docker run -d --name l7-up --net lab7 --ip $SIP -v $PWD/tools/lab7:/lab7:ro -v $PWD/certs:/certs:ro --entrypoint /lab7 alpine:3.22 upstream >/dev/null
RUNCTL=(docker run -d --name l7-ctl --net lab7 --ip $CIP)
case $CTL in
  nginx-1.29|nginx-1.24) "${RUNCTL[@]}" -v $M/nginx.conf:/etc/nginx/lab7.conf:ro nginx:${CTL#nginx-} nginx -c /etc/nginx/lab7.conf -g 'daemon off;' ;;
  haproxy-3.2) "${RUNCTL[@]}" -v $M/haproxy.cfg:/usr/local/etc/haproxy/haproxy.cfg:ro haproxy:3.2 ;;
  haproxy-2.8) "${RUNCTL[@]}" -v $M/haproxy.cfg:/usr/local/etc/haproxy/haproxy.cfg:ro mirror.gcr.io/library/haproxy:2.8 ;;
  envoy-1.37|envoy-1.36) "${RUNCTL[@]}" -v $M/envoy.yaml:/etc/envoy/lab7.yaml:ro envoyproxy/envoy:v${CTL#envoy-}-latest envoy -c /etc/envoy/lab7.yaml --log-level warn ;;
  traefik-3.6|traefik-2.11) "${RUNCTL[@]}" -v $M/traefik-dyn.yml:/etc/traefik/dyn.yml:ro mirror.gcr.io/library/traefik:v${CTL#traefik-} \
      --entryPoints.allow.address=:8441 --entryPoints.block.address=:8442 --providers.file.filename=/etc/traefik/dyn.yml --log.level=INFO ;;
  squid-7.7|squid-6.14) "${RUNCTL[@]}" --add-host allowed.lab.test:$CIP --add-host blocked.lab.test:$CIP --add-host other.lab.test:$CIP -v $M/squid.conf:/etc/squid/lab7.conf:ro -v $PWD/certs:/certs:ro --entrypoint sh lab7/squid-openssl:${CTL#squid-} -c 'mkdir -p /var/log/squid; touch /var/log/squid/lab7.log; chown -R proxy:proxy /var/log/squid; squid -N -f /etc/squid/lab7.conf & exec tail -F /var/log/squid/lab7.log'
      docker run -d --name l7-ctl-nat --network container:l7-ctl --cap-add NET_ADMIN -v $M:/m:ro --entrypoint sh nicolaka/netshoot /m/squid-nat.sh ;;
  *) echo "unknown control $CTL"; exit 1 ;;
esac >/dev/null
sleep 3
for C in $CONDS; do
  O=out/B/$CTL/$C; rm -rf $O; mkdir -p $O
  docker rm -f l7-shaper >/dev/null 2>&1
  docker run -d --name l7-shaper --network container:l7-client --cap-add NET_ADMIN -v $PWD:/lab:ro --entrypoint sh nicolaka/netshoot /lab/shaper.sh $C >/dev/null
  docker run -d --name l7-cap --net host --cap-add NET_ADMIN --cap-add NET_RAW -v $PWD/$O:/cap nicolaka/netshoot tcpdump -i l7br -s 0 -U -w /cap/flows.pcap tcp >/dev/null
  sleep 2
  T=$O/tests.jsonl; since=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  for PQ in on off; do
    for P in 8441 8442; do
      [ $P = 8441 ] && N="allowed other" || N="blocked other"
      docker exec l7-client sh /lab/gorun.sh $PQ $R $CIP $P "" -- $N >> $T
      docker run --rm --network container:l7-client -v $PWD:/lab:ro -v $PWD/certs:/certs:ro --entrypoint sh curlimages/curl:latest /lab/curlrun.sh $PQ $R $CIP $P "" -- $N >> $T
    done
    python3 -I -c "import json,sys; r=int(sys.argv[1]); print(json.dumps([{'url':f'https://{n}.lab.test:{p}/','gap_ms':200} for p,ns in ((8441,('allowed','other')),(8442,('blocked','other'))) for n in ns for _ in range(r)]))" $R > $O/browser-tests.json
    docker exec -w /lab/browse l7-client node browse.js firefox $PQ /lab/$O/browser-tests.json >> $T
  done
  python3 -I -c "import json,sys; r=int(sys.argv[1]); print(json.dumps([{'url':f'https://{n}.lab.test:{p}/','gap_ms':200} for p,ns in ((8441,('allowed','other')),(8442,('blocked','other'))) for n in ns for _ in range(r)]))" $RC > $O/chromium-tests.json
  docker exec -w /lab/browse l7-client node browse.js chromium on /lab/$O/chromium-tests.json >> $T
  sleep 1; docker stop l7-cap >/dev/null; docker rm l7-cap >/dev/null
  docker logs l7-shaper > $O/shaper.log 2>&1
  docker logs --since $since l7-ctl > $O/control.log 2>&1
  echo "$CTL $C: $(grep -c '"ok":true' $T) of $(wc -l < $T) fetches reached the site"
done
docker logs l7-ctl > out/B/$CTL/control-all.log 2>&1
{ docker inspect -f '{{.Config.Image}}' l7-ctl; } > out/B/$CTL/image.txt
docker rm -f l7-ctl l7-ctl-nat l7-shaper >/dev/null 2>&1
