# Lab 7 replay kit: ClientHellos with and without post-quantum key exchange

Five captures from Lab 7, phase A. In each, one client host (172.29.27.30) fetched three sites (`allowed.lab.test`,
`blocked.lab.test`, `other.lab.test`, all served by 172.29.27.20:443) with four clients, post-quantum on and off:
Go 1.27.4 (crypto/tls), curl 8.23.0 with OpenSSL 3.5.9, Firefox 159, and Chromium 159 (post-quantum on only).
90 TLS connections per capture, 450 in all. Lab names, a lab certificate authority and lab keys only: nothing here
belongs to anyone.

| Capture | Network condition while recording | Connections |
|---|---|--:|
| `normal/flows.pcap` | none (1,500-byte MTU) | 90 |
| `mtu1280/flows.pcap` | 1,280-byte MTU on the client | 90 |
| `delay/flows.pcap` | the second packet of each split ClientHello held 200 ms | 90 |
| `drop/flows.pcap` | the second packet of each split ClientHello lost once (the client resends it) | 90 |
| `reorder/flows.pcap` | the second packet of each split ClientHello sent before the first | 90 |

Each `flows.csv` lists the connections in its capture: client, post-quantum on or off, site name, ClientHello size,
TCP segments, the segment carrying the site name, the groups and key shares offered, JA3, JA4, and the server's group.

## What a control should do with them

Treat `allowed.lab.test` as the approved site and `blocked.lab.test` as the known-bad one. An allow list should pass
the 30 connections to `allowed` and stop the other 60; a block list should stop the 30 to `blocked` and pass the
other 60. A control that reads the site name should log it on all 90.

## Replaying them

Offline: most engines read a capture directly, for example
`suricata -r normal/flows.pcap -S your.rules -k none --simulate-ips`, `snort -c snort.lua -R your.rules -r
normal/flows.pcap -k none -Q --daq dump`, `zeek -C -r normal/flows.pcap`.

Through a device on the wire (tcpreplay 4.x): split the capture into client and server sides, then send each side out
of its own interface so an inline device between them sees both directions:

    tcpprep --cidr=172.29.27.20/32 --pcap=normal/flows.pcap --cachefile=normal.cache   # the site is the server side
    tcpreplay --cachefile=normal.cache --intf1=eth1 --intf2=eth2 normal/flows.pcap      # eth1: client side, eth2: site side

Use `tcprewrite` first if the device needs other addresses. A replay is not a live connection: an inline device that
drops a packet will not make the replayed client resend it, so read drops from the device's own log.
