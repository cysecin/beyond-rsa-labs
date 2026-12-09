"""Lab 9j: record the first TLS message (ClientHello) of each connection and close. Usage: listener.py PORT OUT.csv
One row per connection: the client's address (each runtime runs from its own address), the bytes of the TLS records
that carry the hello, its TLS versions, offered groups, key shares, how many signature algorithms it lists and whether
ML-DSA is one of them."""
import csv, socket, struct, sys

GROUPS = {0x1d: "x25519", 0x17: "secp256r1", 0x18: "secp384r1", 0x19: "secp521r1", 0x1e: "x448", 0x100: "ffdhe2048",
          0x101: "ffdhe3072", 0x102: "ffdhe4096", 0x103: "ffdhe6144", 0x104: "ffdhe8192", 0x11ec: "X25519MLKEM768",
          0x11eb: "SecP256r1MLKEM768", 0x11ed: "SecP384r1MLKEM1024", 0x0200: "MLKEM512", 0x0201: "MLKEM768", 0x0202: "MLKEM1024"}
VERS = {0x0304: "1.3", 0x0303: "1.2", 0x0302: "1.1", 0x0301: "1.0"}


def recv_exact(c, n):
    b = b""
    while len(b) < n:
        x = c.recv(n - len(b))
        if not x:
            raise EOFError
        b += x
    return b


def parse(body):
    p = 4 + 2 + 32                                   # handshake header, legacy version, random
    p += 1 + body[p]                                 # session id
    p += 2 + struct.unpack(">H", body[p:p + 2])[0]   # cipher suites
    p += 1 + body[p]                                 # compression
    end = p + 2 + struct.unpack(">H", body[p:p + 2])[0]
    p += 2
    out = {"versions": "", "groups": "", "shares": "", "sigalgs": "", "mldsa_sigalgs": "no"}
    while p + 4 <= end:
        t, n = struct.unpack(">HH", body[p:p + 4])
        d = body[p + 4:p + 4 + n]
        if t == 43:
            out["versions"] = " ".join(VERS.get(struct.unpack(">H", d[1 + i:3 + i])[0], "?") for i in range(0, d[0], 2))
        elif t == 10:
            m = struct.unpack(">H", d[:2])[0]
            out["groups"] = " ".join(GROUPS.get(struct.unpack(">H", d[2 + i:4 + i])[0], hex(struct.unpack(">H", d[2 + i:4 + i])[0])) for i in range(0, m, 2))
        elif t == 51:
            q, sh = 2, []
            while q < 2 + struct.unpack(">H", d[:2])[0]:
                g, k = struct.unpack(">HH", d[q:q + 4])
                sh.append(f"{GROUPS.get(g, hex(g))}({k} B)")
                q += 4 + k
            out["shares"] = " ".join(sh)
        elif t == 13:
            m = struct.unpack(">H", d[:2])[0]
            algs = [struct.unpack(">H", d[2 + i:4 + i])[0] for i in range(0, m, 2)]
            out["sigalgs"] = str(len(algs))
            out["mldsa_sigalgs"] = "yes" if any(a in (0x0904, 0x0905, 0x0906) for a in algs) else "no"
        p += 4 + n
    return out


def main(port, path):
    s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("0.0.0.0", port)); s.listen(8)
    print(f"listening on {port}", flush=True)
    with open(path, "a", newline="") as fh:
        w = csv.writer(fh)
        while True:
            c, addr = s.accept()
            try:
                c.settimeout(10)
                hdr = recv_exact(c, 5)
                ln = struct.unpack(">H", hdr[3:5])[0]
                rec = recv_exact(c, ln)
                body, total = rec, 5 + ln
                while len(body) < 4 or len(body) < 4 + int.from_bytes(body[1:4], "big"):   # hello split over records
                    h2 = recv_exact(c, 5); l2 = struct.unpack(">H", h2[3:5])[0]
                    body += recv_exact(c, l2); total += 5 + l2
                r = parse(body)
                w.writerow([addr[0], total, r["versions"], r["groups"], r["shares"], r["sigalgs"], r["mldsa_sigalgs"]])
                fh.flush()
                print(addr[0], total, r, flush=True)
            except Exception as e:
                print("error", addr, e, flush=True)
            finally:
                c.close()


main(int(sys.argv[1]), sys.argv[2])
