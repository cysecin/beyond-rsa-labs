// Lab 8 (header table raised to 65,536 bytes): Node's own HTTP/2 server (node:http2, nghttp2 underneath), defaults; every path answers with a page.
const http2 = require('http2');
const fs = require('fs');
const PAGE = '<!doctype html><html><head><meta charset="utf-8"><title>lab8</title></head><body>lab8</body></html>';
const s = http2.createSecureServer({ key: fs.readFileSync('/certs/srv.key'), cert: fs.readFileSync('/certs/srv.crt'), allowHTTP1: true, settings: { headerTableSize: 65536 } });
s.on('request', (req, res) => { res.writeHead(200, { 'content-type': 'text/html' }); res.end(PAGE); });
s.on('sessionError', e => console.error('session error', e.message));
s.listen(443, () => console.log('node', process.version, 'on 443'));
