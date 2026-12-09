# Lab 11: Wi-Fi and network sign-in (802.1X)

Company Wi-Fi and wired-port sign-in (802.1X: EAP over RADIUS) between a device and a RADIUS server, captured on the
wire: as shipped, with settings, and with post-quantum certificates.

## What runs

- RADIUS server: FreeRADIUS 3.2.11, the official image (`freeradius/freeradius-server:latest`, Ubuntu 26.04,
  OpenSSL 3.5), with its shipped configuration plus the lab's certificate paths and the settings each run names.
- Device and access point: `eapol_test` from wpa_supplicant 2.11 (Ubuntu 26.04's `eapoltest` package), image
  `lab11/eapol:1` (`Dockerfile.eapol`).
- Sign-in methods: EAP-TLS (device certificate), PEAP with MSCHAPv2, EAP-TTLS with PAP.
- Capture: tcpdump on the lab bridge (netshoot).
- Remote runs: `relay.py` holds every RADIUS packet 10 ms each way between the access point and the server.

## Run it

1. Download `eapoltest_2.11-0ubuntu5_amd64.deb`, `libdbus-1-3_1.16.2-2ubuntu4_amd64.deb` and
   `libpcsclite1_2.4.1-1_amd64.deb` from archive.ubuntu.com into `debs/` (SHA-256 in `debs.sha256`), then
   `docker build -t lab11/eapol:1 -f Dockerfile.eapol .`
2. Certificates: `mkdir certs` and run `gen_certs.sh` in the FreeRADIUS image (command in its header), then
   `for a in certs/*/; do cat $a/root.crt $a/int.crt > $a/ca-bundle.pem; done`.
3. `bash run.sh <run>` for each run below (`N=3` for the remote runs). Default: 5 sign-ins per method and
   certificate. Output lands in `out/<run>/`.

| Run | Server change | Device change |
|---|---|---|
| stock | none | none |
| server13 | `tls_max_version = "1.3"` | none |
| tls13 | `tls_max_version = "1.3"` | `phase1="tls_disable_tlsv1_3=0"` |
| tls13x | as tls13 | as tls13, plus `OPENSSL_CONF` with `Groups = X25519` (`conf/openssl-x25519.cnf`) |
| groupsexample | as tls13, plus the shipped file's example `group_list` uncommented | as tls13 |
| pqcerts | as tls13, with EC-P256, ML-DSA-44, ML-DSA-65, ML-DSA-87 and SLH-DSA-SHA2-128s certificates | as tls13 |
| leafonly | as pqcerts (ML-DSA only), trusted file holds root and intermediate | sends its own certificate only |
| remote-stock, remote | as stock, as pqcerts | through the 20 ms relay |

`conf/default` is the image's default site with its two IPv6 listen sections removed; `conf/*.shipped` are the
image's own files, for comparison. Passwords and the RADIUS secret in `conf/` are throwaway test values for this lab
only.
