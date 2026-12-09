# Beyond RSA: lab setups

The lab setups behind CysecIn's research on turning on post-quantum cryptography. Each folder holds the scripts,
settings, Dockerfiles and run steps for one test, so anyone can build the same lab and run it on their own machine.

Results and analysis are not in this repository. The brief is at
[cysecin.com/beyond-rsa](https://cysecin.com/beyond-rsa), where the full report can be requested.

## The setups

| Test | What the setup runs | Folder |
|---|---|---|
| Phones and laptops | A TLS listener on a Mac that records the first message each client sends; the Mac's browsers and tools, and phones on the same Wi-Fi | [`lab9_devices/`](lab9_devices/) |
| Key exchange and header limits | Seven web servers in Docker (NGINX, Apache httpd, HAProxy, Envoy, Caddy, Node.js, Tomcat), current and older builds, with an OpenSSL client and signed tokens in 8 algorithms | [`lab1x_seven_servers/`](lab1x_seven_servers/) |
| Allow lists | NGINX, HAProxy, Envoy, Traefik and Squid, two releases each; Suricata, Snort 3 and Zeek; a shaper that delays, drops or reorders the second packet of a ClientHello | [`lab7_blind_spot/`](lab7_blind_spot/) |
| Reference stacks | Payments, plant control and clinical stacks in Docker Compose (30, 20 and 14 containers), with a capture on every network segment | [`lab6_follow_one_request/`](lab6_follow_one_request/) |
| Service mesh | Kubernetes 1.34 in kind with Istio 1.32, sidecar and ambient modes | [`lab13_service_mesh/`](lab13_service_mesh/) |
| Calls | WebRTC between Chromium, Firefox and pion; coturn; Kamailio and Asterisk over TLS; emulated packet loss | [`lab12_calls/`](lab12_calls/) |
| Certificates | Root, intermediate and server certificates in 6 algorithms, served by NGINX, with OpenSSL and Chromium clients | [`lab3_pq_certificates/`](lab3_pq_certificates/) |
| Signing speed | ML-DSA, ECDSA and RSA in 10 implementations, built from pinned sources, on one pinned core | [`lab4x_fair_race/`](lab4x_fair_race/), first pass [`lab4_speed/`](lab4_speed/) |
| Token libraries | 14 JWT libraries in Node.js, Python, Go and Java | [`lab5_jwt_libraries/`](lab5_jwt_libraries/) |
| Cookies | Chromium storing a login token as a cookie, 5 token sizes | [`lab1x_browser_cookie/`](lab1x_browser_cookie/) |
| Token tax | 7 clients and 5 servers over HTTP/2 and HTTP/3, gRPC in Go and Java, an Authelia identity provider, a slow-uplink shaper | [`lab8_token_tax/`](lab8_token_tax/) |
| Wi-Fi sign-in | FreeRADIUS and wpa_supplicant's `eapol_test`: EAP-TLS, PEAP and EAP-TTLS, nearby and through a delay relay | [`lab11_wifi_sign_in/`](lab11_wifi_sign_in/) |
| Data that lasts | age, GnuPG and Sequoia backups; rpm package signatures; LMS firmware signatures checked with Mbed TLS | [`lab10_keys_that_last/`](lab10_keys_that_last/) |
| First packet | ClientHello sizes with hybrid key exchange, and a first token test against NGINX | [`lab1_header_and_clienthello/`](lab1_header_and_clienthello/) |
| Re-runs | The same setups pinned to the newest releases of 6 December 2026, plus the LTS lines in wide use | [`rerun-2026-12-06/`](rerun-2026-12-06/) |

## Running a lab

Most labs need only Linux with Docker. Lab 13 also needs kind and kubectl. Lab 9 needs a Mac, and phones on the same
Wi-Fi. Each folder's README gives the steps; output lands in the lab's own `out/` folder.

No private key is in this repository. Each lab makes fresh lab-only certificates and keys with its own script or the
steps in its README. Passwords and secrets in the `conf/` folders are throwaway test values for these labs only.

Everything runs against lab hosts and made-up data. Nothing here touches anyone's systems.

## License

CysecIn's scripts and write-ups are under the MIT License (`LICENSE`). The FreeRADIUS configuration files in
`lab11_wifi_sign_in/conf/` and `rerun-2026-12-06/lab11/conf/` keep their own license (GPL-2.0).

CysecIn · [cysecin.com](https://cysecin.com)
