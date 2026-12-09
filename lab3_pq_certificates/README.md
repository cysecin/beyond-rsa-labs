# Lab 3: post-quantum certificates in the TLS handshake

Certificate chains in six signature algorithms (ECDSA P-256, RSA-2048, ML-DSA-44, ML-DSA-65, ML-DSA-87,
SLH-DSA-SHA2-128s), served by NGINX alone and side by side with a classical certificate, and reached by the OpenSSL
client and by Chromium.

## Run it

Needs Docker, plus Node.js with Playwright's Chromium for the browser checks. Everything runs in the `nginx:1.29`
image (Debian 13, OpenSSL 3.5) with this folder mounted at `/lab`; the server answers as `lab.test`.

```sh
mkdir -p out out_p384 && docker network create lab3
docker run --rm -v "$PWD":/lab nginx:1.29 sh /lab/gen_certs.sh          # root, intermediate and server per algorithm, in work/
docker run -d --name lab3-srv --network lab3 --network-alias lab.test -p 127.0.0.1:8441-8452:8441-8452 \
  -v "$PWD":/lab nginx:1.29 nginx -c /lab/conf/nginx.conf -g 'daemon off;'
docker run --rm --network lab3 -v "$PWD":/lab nginx:1.29 sh /lab/client.sh   # OpenSSL client against every port
node browser.js            # Chromium, handshake only (trust errors switched off)
node browser_trust.js      # Chromium trusting only the ECDSA server key
docker rm -f lab3-srv
```

`conf/nginx.conf` has one server per algorithm on ports 8441 to 8445, and ports 8450 to 8452 holding an ECDSA and an
ML-DSA-65 certificate together, with different signature settings. `client.sh` records the bytes of each handshake
message, the signature used and the key exchange group.

P-384 chain (ECDSA P-384 root and intermediate, P-256 server key): `gen_p384.sh`, NGINX with `conf/nginx_p384.conf`
(ports 8461, 8444 and 8470 to 8472), `client_p384.sh` (3 runs) and `browser_trust_p384.js`. Output lands in `out/`
and `out_p384/`; the certificates in `work/`.
