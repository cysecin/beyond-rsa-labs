#!/usr/bin/env python3
"""Lab #3 re-run: time new TLS connections to each certificate chain across the delay line (delayline.py).

Usage: rtt.py OUT.csv RUNS LINK_LABEL
Client: Python 3.15.2 with OpenSSL 3.5.9 (python:3.15.2-slim), TLS 1.3, default groups (X25519MLKEM768 first), full
certificate check against each chain's own root, no session resumption (every connection is new). Server: the lab's
NGINX 1.31.10 at 10.77.0.2, reached only over tun0. The chains take turns in each round; round 0 is a warm-up.
tcp_connect_ms is one round trip (SYN, SYN-ACK). tls_handshake_ms runs from there to the end of the TLS handshake.
"""
import socket, ssl, sys, time

CHAINS = [(8461, 'ECDSA P-384 CAs', 'EC-P384CA'), (8442, 'RSA-2048', 'RSA-2048'), (8443, 'ML-DSA-44', 'ML-DSA-44'),
          (8444, 'ML-DSA-65', 'ML-DSA-65'), (8445, 'ML-DSA-87', 'ML-DSA-87')]


def main():
    out, runs, link = sys.argv[1], int(sys.argv[2]), sys.argv[3]
    ctx = {}
    for port, _, d in CHAINS:
        c = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        c.minimum_version = ssl.TLSVersion.TLSv1_3
        c.load_verify_locations(f'/lab/work/{d}/root.crt')
        ctx[port] = c
    rows = ['link,run,port,chain,client_port,tcp_connect_ms,tls_handshake_ms']
    for i in range(runs + 1):
        for port, name, _ in CHAINS:
            t0 = time.perf_counter()
            s = socket.create_connection(('10.77.0.2', port), timeout=10)
            t1 = time.perf_counter()
            cport = s.getsockname()[1]
            tls = ctx[port].wrap_socket(s, server_hostname='lab.test')
            t2 = time.perf_counter()
            tls.close()
            if i:
                rows.append(f'{link},{i},{port},{name},{cport},{(t1 - t0) * 1000:.2f},{(t2 - t1) * 1000:.2f}')
            time.sleep(0.15)
    with open(out, 'w') as f:
        f.write('\n'.join(rows) + '\n')
    print(f'{link}: {len(rows) - 1} connections', flush=True)


if __name__ == '__main__':
    main()
