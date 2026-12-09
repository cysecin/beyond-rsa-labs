# Lab 12: calls (WebRTC, TURN, SIP over TLS)

Calls between browsers, from a browser to a media server, through a TURN relay, and on SIP servers, with the call's
handshakes captured on the wire, on a clean network and with emulated packet loss.

## Run it

Needs Docker, the `mcr.microsoft.com/playwright:v1.65.2-noble` image, `nicolaka/netshoot` (tcpdump, iptables),
`coturn/coturn`, Go 1.24 or newer for the pion answerer, and the SIP image built from `sip/Dockerfile`.

Lab certificates first (an ECDSA P-384 test CA, P-256 server keys for TURN and SIP):

```sh
mkdir -p certs logs captures && cd certs
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-384 -nodes -keyout ca.key -out ca.crt -days 30 -subj "/CN=Lab 12 test CA"
for n in turn:172.29.12.20 sip:172.29.12.30; do h=${n%%:*}; ip=${n#*:}
  openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout $h.key -out $h.csr -subj "/CN=$h.lab12.test"
  printf 'subjectAltName=DNS:%s.lab12.test,IP:%s\nextendedKeyUsage=serverAuth\n' $h $ip > $h.ext
  openssl x509 -req -in $h.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 30 -sha384 -extfile $h.ext -out $h.crt
done; cd ..
```

Then the calls:

```sh
docker network create --subnet 172.29.12.0/24 lab12
docker run -d --name l12-pw --network lab12 --ip 172.29.12.10 --cap-add NET_ADMIN --shm-size 1g -v $PWD:/lab \
  mcr.microsoft.com/playwright:v1.65.2-noble sleep infinity
docker exec -w /lab/node l12-pw npm install --no-audit --no-fund playwright-core@1.65.2
(cd pion && go build -o pion-answerer .)
docker exec -d l12-pw sh -c '/lab/pion/pion-answerer > /lab/logs/pion.log 2>&1'     # 127.0.0.1:8080
docker run -d --name cap12 --net container:l12-pw -v $PWD/captures:/cap nicolaka/netshoot tcpdump -i any -s 0 -U -w /cap/A.pcap udp
docker exec -w /lab/node -e LABEL=A -e TRIALS=3 \
  -e PAIRS='chromium>chromium,firefox>firefox,chromium>firefox,firefox>chromium,chromium>pion,firefox>pion,chromium>pion-server,firefox>pion-server' \
  l12-pw node calls12.js
docker exec -w /lab/node -e LABEL=A-ffpqoff -e FFPQ=off -e TRIALS=3 -e PAIRS='firefox>firefox,chromium>firefox,firefox>chromium' l12-pw node calls12.js
docker rm -f cap12
# B: the same with a new capture (B.pcap), LABEL=B-ffshare, FFSHARE=on,
#    PAIRS='firefox>firefox,chromium>firefox,firefox>chromium,firefox>pion-server'
./loss12.sh                               # 0, 10 and 20% loss, 15 calls per setting
```

TURN: `coturn/coturn` on 172.29.12.20 with the lab certificate and `--dtls`, probed with `openssl s_client` and
`openssl s_client -dtls`; calls relayed through it are in `../rerun-2026-12-06/lab12/`. SIP:
`docker run --rm -v $PWD:/lab:ro -v $PWD/certs:/certs:ro lab12/sip:2604 sh /lab/sip/run_sip.sh` and
`sip/check_none2.sh`.

| File | What it does |
|---|---|
| `node/calls12.js` | One call per trial between two browsers, or from a browser to pion; records connection and data channel times and each side's transport stats in `logs/<label>.jsonl` |
| `pion/` | The pion/webrtc answerer (Go); `go.mod` pins pion/webrtc v4.2.29 and pion/dtls v3.1.16 |
| `loss12.sh` | The packet-loss runs |
| `sip/` | The Ubuntu 26.04 SIP image, the Kamailio config, the Asterisk probes |
