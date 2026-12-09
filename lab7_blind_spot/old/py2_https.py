# Lab 7, phase C: an HTTPS site on CentOS 7.9's own Python 2.7.5 and OpenSSL 1.0.2k (TLS 1.2 at most).
import BaseHTTPServer, SocketServer, ssl, sys


class H(BaseHTTPServer.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0"

    def do_GET(self):
        body = "upstream-centos7 %s %s\n" % (ssl.OPENSSL_VERSION.replace(" ", "_"), self.connection.cipher()[0])
        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *a):
        sys.stderr.write("%s:%s %s\n" % (self.client_address[0], self.client_address[1], fmt % a))


class S(SocketServer.ThreadingMixIn, BaseHTTPServer.HTTPServer):
    daemon_threads = True


srv = S(("0.0.0.0", 443), H)
ctx = ssl.SSLContext(ssl.PROTOCOL_SSLv23)
ctx.load_cert_chain("/certs/upstream.crt", "/certs/upstream.key")
srv.socket = ctx.wrap_socket(srv.socket, server_side=True, do_handshake_on_connect=False)
sys.stderr.write("listening, %s\n" % ssl.OPENSSL_VERSION)
srv.serve_forever()
