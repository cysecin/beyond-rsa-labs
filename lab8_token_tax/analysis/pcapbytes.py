"""Bytes each way in a pcap (Ethernet, IPv4): TCP or UDP payload bytes and packets from the client address to the
server address and back. Usage: python3 pcapbytes.py <pcap> <client ip> <server ip>  -> one JSON line"""
import json, socket, struct, sys


def count(path, cli, srv):
    up = down = upn = downn = 0
    with open(path, 'rb') as f:
        gh = f.read(24)
        endian = '<' if gh[:4] in (b'\xd4\xc3\xb2\xa1', b'\x4d\x3c\xb2\xa1') else '>'
        linktype = struct.unpack(endian + 'I', gh[20:24])[0]
        while True:
            rh = f.read(16)
            if len(rh) < 16:
                break
            incl = struct.unpack(endian + 'IIII', rh)[2]
            pkt = f.read(incl)
            off = 14 if linktype == 1 else 16  # Ethernet, or Linux cooked capture
            eth_type = struct.unpack('>H', pkt[off - 2:off])[0]
            if eth_type != 0x0800:
                continue
            ip = pkt[off:]
            ihl = (ip[0] & 15) * 4
            total = struct.unpack('>H', ip[2:4])[0]
            proto = ip[9]
            s, d = socket.inet_ntoa(ip[12:16]), socket.inet_ntoa(ip[16:20])
            l4 = ip[ihl:]  # the capture keeps only the first bytes of each packet; sizes come from the headers
            if proto == 6:
                payload = total - ihl - ((l4[12] >> 4) * 4)
            elif proto == 17:
                payload = struct.unpack('>H', l4[4:6])[0] - 8
            else:
                continue
            if s == cli and d == srv:
                up += payload; upn += 1
            elif s == srv and d == cli:
                down += payload; downn += 1
    return {'up_bytes': up, 'up_packets': upn, 'down_bytes': down, 'down_packets': downn}


if __name__ == '__main__':
    print(json.dumps(count(sys.argv[1], sys.argv[2], sys.argv[3])))
