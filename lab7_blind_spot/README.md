# Lab 7: site-name controls and the post-quantum ClientHello

A post-quantum ClientHello is large enough to cross the network in two packets. This lab puts the controls that
decide by the site name (SNI) in that hello, such as allow and block lists, intrusion prevention, site-name routers
and proxies, between real clients and a lab site, while a shaper holds, drops or reorders the second packet.

Everything runs in Docker on one Linux host, with no network emulator: `tools/lab7 shaper` (Go, iptables NFQUEUE)
acts on the second packet of each ClientHello as a lossy or jittery network would.

| File | What it does |
|---|---|
| `setup.sh`, `gen_certs.sh` | Lab certificates (in `certs/`), the Go tools, the Docker network, the client container |
| `tools/main.go` | One static binary: `upstream` (the site), `probe` (Go TLS client), `shaper` (network conditions) |
| `browse/browse.js` | Chromium 159 and Firefox 159 through Playwright 1.65 (post-quantum off in Firefox: `security.tls.enable_kyber=false`) |
| `gorun.sh`, `curlrun.sh` | Go and curl (OpenSSL 3.5) fetches, one JSON line each |
| `shaper.sh` | Starts the shaper in the client's network namespace for one condition |
| `runA.sh` | Phase A: every client straight to the site under 5 conditions, one capture each |
| `ids/` | Suricata 8.0.8 and 7.0.17, Snort 3.10, Zeek 9.0.2 and 8.0.12 over the phase A captures; rules in `ids/rules/` |
| `controls/` | NGINX, HAProxy, Envoy, Traefik and Squid configurations (allow list on port 8441, block list on 8442) |
| `runB.sh` | Phase B: one control at a time between the clients and the site, 64 fetches per condition |
| `squid/`, `squid6/` | Squid 7.7 (Ubuntu 26.04) and 6.14 (Ubuntu 24.04) images built from the distributions' own packages, checked against the signed indexes (`debs.sha256`) |
| `runL.sh` | Live inline Suricata (NFQUEUE) with real clients |
| `old/`, `runC.sh` | Phase C: old servers still in service (CentOS 7.9, NGINX 1.18, Java 8) facing today's clients |
| `kit/` | The phase A captures as a replay kit for anyone's own controls |

## Run it

`bash setup.sh`, then `bash runA.sh`, `bash ids/run_suricata.sh`, `bash ids/run_snort.sh`, `bash ids/run_zeek.sh`,
and `bash runB.sh <control>` for each control (`nginx-1.29 nginx-1.24 haproxy-3.2 haproxy-2.8 envoy-1.37 envoy-1.36
traefik-3.6 traefik-2.11 squid-7.7 squid-6.14`; build the two Squid images first from `squid/` and `squid6/`), then
`bash runL.sh`, `RSETS=allow-reject bash runL.sh`, and `bash runC.sh`. Phase C needs the Java site's lab key store and
class first:

    (cd old && openssl pkcs12 -export -in ../certs/upstream.crt -inkey ../certs/upstream.key -out up.p12 \
        -passout pass:lab7 -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1)
    docker run --rm -v $PWD/old:/old eclipse-temurin:8-jdk javac -d /old/j8 /old/J8.java

Output lands in `out/`, one folder per phase and condition, with every image and client version in
`out/versions.txt`. The downloaded Ubuntu packages for the Squid images are not included; their names and SHA-256
sums are in `debs.sha256`.
