#!/usr/bin/env python3
"""Lab #3 re-run: a packet delay line between two containers, to time the round trips a certificate chain costs.

This VM's kernel has no netem, so the two containers talk across a pair of TUN devices and this process holds every
IP packet for a fixed time before passing it on. TCP runs end to end inside the two containers, so the server's own
initial congestion window (RFC 6928: 10 segments) decides when it has to stop and wait for an acknowledgement.

Usage: delayline.py SERVER_PID CLIENT_PID ONE_WAY_MS [PACKET_LOG.csv]
Creates tun0 in the server's network namespace (10.77.0.2) and in the client's (10.77.0.1), point to point, MTU 1500,
and delays each packet ONE_WAY_MS in each direction (round trip = 2 x ONE_WAY_MS). No bandwidth limit, no loss.
Runs in a privileged container with --pid host. Python 3.12 or later (os.setns).
"""
import collections, fcntl, os, select, signal, socket, struct, sys, time

TUNSETIFF, IFF_TUN, IFF_NO_PI = 0x400454CA, 0x0001, 0x1000
SIOCGIFFLAGS, SIOCSIFFLAGS, SIOCSIFADDR, SIOCSIFDSTADDR, SIOCSIFNETMASK, SIOCSIFMTU = (
    0x8913, 0x8914, 0x8916, 0x8918, 0x891C, 0x8922)
IFF_UP, IFF_RUNNING = 0x1, 0x40


def ifreq(name, payload=b''):
    return (name.encode().ljust(16, b'\0') + payload).ljust(40, b'\0')


def sockaddr(ip):
    return struct.pack('=H2s4s8s', socket.AF_INET, b'\0\0', socket.inet_aton(ip), b'\0' * 8)


def make_tun(pid, local, peer, mtu=1500, name='tun0'):
    home = os.open('/proc/self/ns/net', os.O_RDONLY)
    target = os.open(f'/proc/{pid}/ns/net', os.O_RDONLY)
    os.setns(target, os.CLONE_NEWNET)
    try:
        fd = os.open('/dev/net/tun', os.O_RDWR)
        fcntl.ioctl(fd, TUNSETIFF, ifreq(name, struct.pack('H', IFF_TUN | IFF_NO_PI)))
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        fcntl.ioctl(s, SIOCSIFADDR, ifreq(name, sockaddr(local)))
        fcntl.ioctl(s, SIOCSIFNETMASK, ifreq(name, sockaddr('255.255.255.255')))
        fcntl.ioctl(s, SIOCSIFDSTADDR, ifreq(name, sockaddr(peer)))
        fcntl.ioctl(s, SIOCSIFMTU, ifreq(name, struct.pack('i', mtu)))
        flags = struct.unpack('H', fcntl.ioctl(s, SIOCGIFFLAGS, ifreq(name))[16:18])[0]
        fcntl.ioctl(s, SIOCSIFFLAGS, ifreq(name, struct.pack('H', flags | IFF_UP | IFF_RUNNING)))
        s.close()
    finally:
        os.setns(home, os.CLONE_NEWNET)
        os.close(target)
        os.close(home)
    return fd


def tcp_fields(pkt):
    """(sport, dport, flags, seq, ack, payload bytes) for an IPv4 TCP packet, else None."""
    if len(pkt) < 40 or pkt[0] >> 4 != 4 or pkt[9] != 6:
        return None
    ihl = (pkt[0] & 15) * 4
    total = struct.unpack('!H', pkt[2:4])[0]
    sport, dport, seq, ack = struct.unpack('!HHII', pkt[ihl:ihl + 12])
    doff = (pkt[ihl + 12] >> 4) * 4
    return sport, dport, pkt[ihl + 13], seq, ack, total - ihl - doff


def main():
    spid, cpid, one_way = int(sys.argv[1]), int(sys.argv[2]), float(sys.argv[3]) / 1000.0
    log = open(sys.argv[4], 'w') if len(sys.argv) > 4 else None
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    fs = make_tun(spid, '10.77.0.2', '10.77.0.1')
    fc = make_tun(cpid, '10.77.0.1', '10.77.0.2')
    queue = {fs: collections.deque(), fc: collections.deque()}  # packets waiting to be written to this fd
    to, tag = {fc: fs, fs: fc}, {fc: 'c2s', fs: 's2c'}
    if log:
        log.write('t_s,dir,sport,dport,flags,seq,ack,payload_bytes\n')
    t0 = time.monotonic()
    print(f'ready: one-way delay {one_way * 1000:g} ms', flush=True)
    try:
        while True:
            now, wait = time.monotonic(), None
            for fd, q in queue.items():
                while q and q[0][0] <= now:
                    os.write(fd, q.popleft()[1])
                if q:
                    w = q[0][0] - now
                    wait = w if wait is None else min(wait, w)
            readable, _, _ = select.select([fs, fc], [], [], wait)
            now = time.monotonic()
            for fd in readable:
                pkt = os.read(fd, 65536)
                queue[to[fd]].append((now + one_way, pkt))
                f = tcp_fields(pkt) if log else None
                if f:
                    log.write(f'{now - t0:.6f},{tag[fd]},{f[0]},{f[1]},{f[2]:#04x},{f[3]},{f[4]},{f[5]}\n')
    finally:
        if log:
            log.close()


if __name__ == '__main__':
    main()
