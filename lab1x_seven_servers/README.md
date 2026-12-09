# Lab 1x: seven web servers

The same signed tokens and TLS checks against seven common web servers, each in its official Docker image:
NGINX 1.29, Apache httpd 2.4, HAProxy 3.2, Envoy 1.36, Caddy 2, Node.js 24 and Tomcat 11.

## Run it

Needs only Docker.

    sh run_lab.sh            # runs A, B and C
    sh run_older_builds.sh   # run D: older builds still published on Docker Hub

| Run | Servers | Settings |
|---|---|---|
| A | all seven | stock limits (`conf/*-A.*`) |
| B | all seven | each server's own header limit set to 64 KiB (`conf/*-B.*`) |
| C | Envoy | one `tls_params` line listing the hybrid group (`conf/envoy-hybrid.yaml`) |
| D | NGINX 1.24, httpd 2.4.62, HAProxy 2.8, Node.js 20 | the run A configs, TLS only |

| File | What it does |
|---|---|
| `gen.sh` | Throwaway test certificate and one token per algorithm (ES256, ML-DSA-44/65/87, SLH-DSA-SHA2-128s/128f/192s/256f), same claim set as Lab 1 |
| `headers.py` | Sends each token as exact bytes over a plain socket, then finds the largest header line each server takes by binary search |
| `client.sh` | `openssl s_client` offering the browser-like pair (X25519MLKEM768 and X25519), the hybrid group alone, and X25519 alone |
| `conf/` | One config per server and run; `server.js` is the Node.js server, `docroot/` the page Tomcat serves |

Output lands in `out/`, with every image digest in `out/versions.txt`.
