import socket, struct, sys, json
NAMES = {0x0904: "mldsa44", 0x0905: "mldsa65", 0x0906: "mldsa87", 0x0403: "ecdsa_secp256r1_sha256", 0x0503: "ecdsa_secp384r1_sha384",
         0x0603: "ecdsa_secp521r1_sha512", 0x0804: "rsa_pss_rsae_sha256", 0x0805: "rsa_pss_rsae_sha384", 0x0806: "rsa_pss_rsae_sha512",
         0x0401: "rsa_pkcs1_sha256", 0x0501: "rsa_pkcs1_sha384", 0x0601: "rsa_pkcs1_sha512", 0x0203: "ecdsa_sha1", 0x0201: "rsa_pkcs1_sha1",
         0x0807: "ed25519", 0x0808: "ed448"}
GROUPS = {0x11ec: "X25519MLKEM768", 0x001d: "x25519", 0x0017: "secp256r1", 0x0018: "secp384r1", 0x0019: "secp521r1", 0x0100: "ffdhe2048", 0x0101: "ffdhe3072", 0x6399: "X25519Kyber768Draft00", 0x11eb: "SecP256r1MLKEM768", 0x11ed: "SecP384r1MLKEM1024"}
port = int(sys.argv[1]); out = sys.argv[2]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1", port)); s.listen(5)
res = []
for _ in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _a = s.accept(); c.settimeout(5); data = b""
    try:
        while len(data) < 5 or len(data) < 5 + struct.unpack(">H", data[3:5])[0]:
            ch = c.recv(65536)
            if not ch: break
            data += ch
    except Exception: pass
    c.close()
    if len(data) < 9 or data[0] != 0x16: res.append({"err": data[:20].hex()}); continue
    rec = data[5:5 + struct.unpack(">H", data[3:5])[0]]
    hs = rec[4:]
    p = 2 + 32; sid = hs[p]; p += 1 + sid
    cs = struct.unpack(">H", hs[p:p+2])[0]; p += 2 + cs
    cm = hs[p]; p += 1 + cm
    el = struct.unpack(">H", hs[p:p+2])[0]; p += 2; end = p + el
    r = {"record_bytes": len(rec) + 5}
    while p + 4 <= end:
        t, l = struct.unpack(">HH", hs[p:p+4]); body = hs[p+4:p+4+l]; p += 4 + l
        if t == 13:
            n = struct.unpack(">H", body[:2])[0]
            r["sigalgs"] = [NAMES.get(struct.unpack(">H", body[2+i:4+i])[0], hex(struct.unpack(">H", body[2+i:4+i])[0])) for i in range(0, n, 2)]
        if t == 10:
            n = struct.unpack(">H", body[:2])[0]
            r["groups"] = [GROUPS.get(struct.unpack(">H", body[2+i:4+i])[0], hex(struct.unpack(">H", body[2+i:4+i])[0])) for i in range(0, n, 2)]
        if t == 51:
            n = struct.unpack(">H", body[:2])[0]; q = 2; ks = []
            while q < 2 + n:
                g, kl = struct.unpack(">HH", body[q:q+4]); ks.append(GROUPS.get(g, hex(g))); q += 4 + kl
            r["key_shares"] = ks
    res.append(r)
json.dump(res, open(out, "w"), indent=1)
