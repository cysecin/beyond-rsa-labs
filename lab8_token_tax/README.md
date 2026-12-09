# Lab 8: the token tax

What a signed login token costs on every later request: header bytes over HTTP/2 and HTTP/3, seconds on a slow
mobile uplink, header limits on servers and gRPC services, the tokens a real identity provider issues, signed SAML
login addresses, and ML-DSA passkeys in a browser. Everything runs in Docker on one Linux host, with open-source
software only.

## Needs

Docker; the images `mcr.microsoft.com/playwright:v1.65.2-noble`, `golang:1.27`, `alpine:3.22`, `nicolaka/netshoot`,
`curlimages/curl`, `nginx:1.29`, `envoyproxy/envoy:v1.37-latest`, `haproxy:3.2`, `caddy:2`, `node:24-slim`,
`mcr.microsoft.com/openjdk/jdk:25-ubuntu`, `authelia/authelia:4.39`; Maven for the grpc-java build.

## Run order

1. `./setup.sh`: the lab CA and server certificate (`gen_certs.sh`), the Go tool `tools/lab8`, the four test tokens
   (`lab8 tokens`: ES256 and ML-DSA-44/65/87 JWTs with the same claims), playwright-core, the network `lab8`
   (172.29.28.0/24) and the client container `l8-client`.
2. `servers/start.sh`: NGINX (.11), Envoy (.12), HAProxy (.13), Caddy (.14) and a Node HTTP/2 server (.15), each
   answering `/api/...` over HTTP/1.1, HTTP/2 and HTTP/3 (Node: no HTTP/3).
3. `./runA.sh` (Phases A and A2): 7 clients x 5 tokens x 100 calls on one connection against `h2srv`, a small Go
   HTTP/2 server that decodes every HPACK header block itself and logs its size and representation. A: the default
   4,096-byte header table; A2: 65,536.
4. `./runB0.sh` (each server's HTTP/2 and HTTP/3 settings), `./runB.sh` (Chromium's wire bytes to every server over
   HTTP/2 and HTTP/3, captured with tcpdump), `./runB2.sh` (how many token-sized headers each server takes),
   `./runBfix.sh` (Envoy, HAProxy and Node restarted with a 65,536-byte HTTP/2 header table, then the defaults back).
5. gRPC: build `grpcjava/` (`mvn -q -B package dependency:copy-dependencies -DoutputDirectory=target/lib`), run
   `servers/start-grpc.sh` (grpc-go at .16, grpc-java at .17, library defaults), then `./runD.sh`.
6. Identity provider: `idp/start.sh` starts Authelia (.18) with ES256 and ML-DSA-44/65/87 signing keys (make your own
   keys, secrets and user file first; none ship here). `./runE1.sh` signs in through Chromium once per algorithm
   (`browse/oidc8.js`: authorization code with PKCE) and checks every signature with `lab8 verify`; `./runE.sh`
   repeats Phase A with the provider's own access tokens.
7. `./runF.sh`: signed SAML login addresses, and the longest address each server takes.
8. `./runG.sh`: passkeys in Chromium's virtual authenticator, checked with Node's OpenSSL, and ID tokens as cookies
   in all three browser engines (needs Phase E1).
9. `./runC.sh` and `./runC2.sh`: seconds per 100 calls over a 750 kbit/s, 150 ms uplink, three rounds. Nothing else
   heavy should run at the same time.

The shaper (`lab8 shaper`) holds each client packet in an NFQUEUE inside the server's network namespace and releases
it at the link rate after the delay. It sits there rather than on the client's own stack, where Linux's TCP Small
Queues would count held packets as still queued.

Output lands in `out/`, one folder per phase.
