# Runs inside python:3.15.2-slim on the lab network. Usage: python3 headers.py A|B [servers...]
# Sends each request as exact bytes over a plain socket, so nothing on the client side caps the header size.
# Re-run of 6 Dec 2026: same tests as 4 Dec, plus "two headers" (an ID token in Authorization: Bearer and an access
# token in X-Forwarded-Access-Token, the two headers oauth2-proxy passes upstream when both options are on).
import csv, socket, sys
RUN = sys.argv[1]; W = "/lab/work"; O = "/lab/out"
SERVERS = sys.argv[2:] or ["nginx", "httpd", "haproxy", "envoy", "caddy", "node", "tomcat", "nginx130", "haproxy34", "node24"]
ALGS = ["ES256", "ML-DSA-44", "ML-DSA-65", "ML-DSA-87", "SLH-DSA-SHA2-128s", "SLH-DSA-SHA2-128f", "SLH-DSA-SHA2-192s", "SLH-DSA-SHA2-256f"]

def send(host, lines):
    req = ("GET / HTTP/1.1\r\nHost: lab\r\nUser-Agent: cysecin-lab/2\r\nAccept: */*\r\n" + lines + "\r\nConnection: close\r\n\r\n").encode()
    data = b""
    try:
        s = socket.create_connection((host, 8080), timeout=15)
        try:
            s.sendall(req)
        except OSError:
            pass                      # the server may stop reading once the limit is hit; read what it said
        while True:
            chunk = s.recv(65536)
            if not chunk:
                break
            data += chunk
        s.close()
    except OSError:
        pass
    head, _, body = data.partition(b"\r\n\r\n")
    status = head.split(b"\r\n")[0].decode("latin-1") if head.startswith(b"HTTP/") else "connection closed, no status line"
    return status, data

rows, shown = [], set()
rej = open(f"{O}/run-{RUN}_rejections.txt", "w")
for s in SERVERS:
    for alg in ALGS:
        t = open(f"{W}/jwt_{alg}.txt").read()
        tests = (("auth1", "Authorization: Bearer " + t),
                 ("cookie2", f"Cookie: id_token={t}; access_token={t}"),
                 ("twohdr", f"Authorization: Bearer {t}\r\nX-Forwarded-Access-Token: {t}"))
        for test, lines in tests:
            status, raw = send(f"srv-{s}", lines)
            rows.append([RUN, s, alg, test, len(lines) + 2, status])
            if " 200" not in status and (s, test) not in shown:
                shown.add((s, test))
                txt = raw.decode("latin-1").replace("\r", "")
                txt = "\n".join(l for l in txt.split("\n") if not l.lower().startswith("date:"))
                rej.write(f"=== {s} ({alg}, {test}, {len(lines) + 2} bytes) ===\n{txt[:900]}\n\n")
with open(f"{O}/run-{RUN}_headers.csv", "w", newline="") as f:
    w = csv.writer(f); w.writerow(["run", "server", "alg", "test", "header_bytes", "status_line"]); w.writerows(rows)

# The exact cut-off: largest single header line (name, value and CRLF) each server accepts, by binary search.
with open(f"{O}/run-{RUN}_limits.csv", "w", newline="") as f:
    w = csv.writer(f); w.writerow(["run", "server", "largest_header_line_accepted_bytes", "first_rejected_bytes", "rejection_status"])
    for s in SERVERS:
        ok = lambda n: " 200" in send(f"srv-{s}", "X-Fill: " + "a" * (n - 10))[0]
        lo, hi = 64, 262144
        if ok(hi):
            w.writerow([RUN, s, f">{hi}", "", ""]); continue
        while hi - lo > 1:
            mid = (lo + hi) // 2
            lo, hi = (mid, hi) if ok(mid) else (lo, mid)
        w.writerow([RUN, s, lo, hi, send(f"srv-{s}", "X-Fill: " + "a" * (hi - 10))[0]])
