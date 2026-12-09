# Pinned versions for the 6 December 2026 re-runs

Rule: the newest stable release of each product on 6 December 2026, read that day from the project's own channel
(Docker Hub official images, nodejs.org, npm, PyPI, the Go module proxy, Maven Central, git tags). Where many sites run
an older supported line (an LTS), its newest release is tested too and named as such. Each run records the exact image
digests in its `out/versions.txt`.

## Web servers (Lab 1x, Lab 3)

| Server | Newest release | Also tested (LTS line) | TLS library inside |
|---|---|---|---|
| NGINX | 1.31.10 (mainline) | 1.30.8 (stable) | OpenSSL 3.5.9 (Debian 13) |
| Apache httpd | 2.4.71 | | OpenSSL 3.5.9 (Debian 13) |
| HAProxy | 3.5.0 | 3.4.9 (LTS) | OpenSSL 3.5.9 |
| Envoy | 1.40.2 | | BoringSSL |
| Caddy | 2.11.9 | | Go 1.27.3 crypto/tls |
| Node.js | 26.14.0 (LTS) | 24.23.0 (LTS) | OpenSSL 3.5.9 |
| Apache Tomcat | 11.0.29 on Temurin 25.0.5.1 | | JSSE (Java 25) |

Distribution packages: Ubuntu 22.04.5, 24.04.5 and 26.04.1 LTS, each with its own nginx, Apache and OpenSSL
packages. `lab1x/lts/build_images.sh` also builds Debian 12 and 13 and AlmaLinux 9 and 10; add them to `DISTROS` in
`run_lts_packages.sh` to include them.

Clients: OpenSSL 3.5.9 (in nginx:1.31.10), Python 3.15.2, Chromium 159.0.8154.6 (Playwright 1.65.2).

## Runtimes and token libraries (Lab 5)

Runtimes: Node.js 26.14.0, 24.23.0, 22.23.5 · Python 3.15.2, 3.13.18 · Go 1.27.4, 1.26.11 · Java (Temurin)
25.0.5.1, 21.0.13.1, 27.0.1.1.

Libraries: jose 6.3.0, jsonwebtoken 9.0.3, fast-jwt 6.3.7; jwcrypto 1.6.3, PyJWT 2.15.1, joserfc 1.8.0,
Authlib 1.9.11, python-jose 3.5.0, cryptography 51.0.1; go-jose v4.1.9, golang-jwt v5.4.0; nimbus-jose-jwt 10.11,
jose4j 0.9.7, jjwt 0.13.0, java-jwt 4.6.2, Bouncy Castle 1.87.

## Crypto libraries (Lab 4x)

OpenSSL 4.1.1 and 3.5.9 (LTS line, Debian 13 package), liboqs 0.16.0, AWS-LC 5.15.0, BoringSSL main (pinned commit
of 6 December), Go 1.27.4 crypto/mldsa, Cloudflare CIRCL 1.6.5, Java 25 with Bouncy Castle 1.87, .NET 10.

## Services

FreeRADIUS 3.2.11 (Lab 11) · coturn 4.19.2 (Lab 12).
