// Node.js. Run A: no maxHeaderSize, so the default applies. Run B: MAX=65536. TLS: certificate only.
const http = require('http'), https = require('https'), fs = require('fs');
const opt = process.env.MAX ? { maxHeaderSize: Number(process.env.MAX) } : {};
const ok = (req, res) => { res.writeHead(200, { 'content-type': 'text/plain' }); res.end('accepted\n'); };
http.createServer(opt, ok).listen(8080);
https.createServer({ ...opt, key: fs.readFileSync('/lab/work/srv.key'), cert: fs.readFileSync('/lab/work/srv.crt') }, ok).listen(8443);
