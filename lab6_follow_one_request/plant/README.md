# Lab 6: plant control reference stack

A reference stack shaped like a small plant control network for water and power, built from open-source software in
Docker. One 45-second operating session runs through it, with remote access, while every segment is captured.

## What runs

| Segment | Containers |
|---|---|
| Field sites | pump-station PLC (Modbus/TCP Security on 802 and an OPC UA server on 4840: pymodbus 3.16.3, asyncua 2.1.0), legacy PLC (plain Modbus/TCP on 502), substation RTU (IEC 104 over TLS on 19998, c104 2.2.1), protection relay (IEC 61850 MMS over TLS on 3782, libiec61850 1.6.1 via pyiec61850-ng), IIoT tank sensor (MQTT over TLS) |
| Control room | SCADA master (polls every device, writes a set point, publishes to MQTT; c104 2.2.0 as the IEC 104 client), Mosquitto 2.1.4, Node-RED 5.0.10, historian collector, engineering workstation (OpenSSH) |
| Operations | historian (PostgreSQL 18.7 with TimescaleDB 2.32.2), Grafana 13.3.2, the operator's browser (Playwright Chromium) |
| WAN and remote access | strongSwan 6.1.0 IKEv2 gateway and client, a WireGuard (wireguard-go) pair, the engineer's SSH client; in the wrap runs a HAProxy 3.2.28 gateway at each end |

## Run it

1. `mkdir -p certs && bash gen_certs.sh`: TLS and OPC UA certificates from the Lab 6 test CA in `../certs` (run
   `bash ../gen_certs.sh` first). Then an ed25519 key pair:
   `mkdir -p conf/ssh && ssh-keygen -t ed25519 -N "" -f conf/ssh/admin_ed25519`.
2. Download the Python wheels into `wheels/` and `wheels-scada/` (see the Dockerfiles), then
   `docker build -t lab6/plant-py:1 .` and `docker build -f Dockerfile.scada -t lab6/plant-scada:1 .`.
3. `bash run.sh stock`, `bash run.sh settings`, `bash run.sh wrap`, `bash run.sh wraptls`. Output lands in
   `out/<run>/`.

| Run | Files |
|---|---|
| stock | `compose.yml` |
| settings | + `compose.settings.yml`, `run-settings.env` (IKE proposal) |
| wrap | + `compose.wrap.yml`, `conf/haproxy/cc-gw.cfg`, `conf/haproxy/site-gw.cfg`, `run-wrap.env` |
| wraptls | + `compose.wraptls.yml`, `conf/haproxy/cc-gw-tls.cfg`, `conf/haproxy/site-gw-tls.cfg`, `run-wraptls.env` |

Passwords and pre-shared keys in `conf/` and the compose files are throwaway test values for this lab only.
