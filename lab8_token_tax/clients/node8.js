// Lab 8 Node client: N calls over one HTTP/2 session (node:http2, which encodes headers with nghttp2), each with
// "authorization: Bearer <token>" or no token, one after another (seq) or all at once (par). Prints one JSON line.
// Usage: node node8.js <base url ending in /> <token file|none> <n> <seq|par> <label>
const http2 = require('http2');
const fs = require('fs');
const [base, tokfile, n, mode, label] = process.argv.slice(2);
const tok = tokfile === 'none' ? '' : fs.readFileSync(tokfile, 'utf8').trim();
const u = new URL(base);
const s = http2.connect(u.origin, { ca: fs.readFileSync('/certs/ca.crt') });
const codes = {};
let firstErr = '';
const one = i => new Promise(res => {
  const h = { ':method': 'GET', ':path': u.pathname + i };
  if (tok) h.authorization = 'Bearer ' + tok;
  const r = s.request(h);
  let st = 'error';
  r.on('response', hd => { st = String(hd[':status']); });
  r.on('data', () => {});
  r.on('end', () => { codes[st] = (codes[st] || 0) + 1; res(); });
  r.on('error', e => { firstErr = firstErr || e.message; codes.error = (codes.error || 0) + 1; res(); });
  r.end();
});
(async () => {
  const t0 = process.hrtime.bigint();
  await one(0); // the first call opens the session, as in the other clients
  if (mode === 'par') await Promise.all([...Array(+n - 1).keys()].map(i => one(i + 1)));
  else for (let i = 1; i < +n; i++) await one(i);
  const ms = Number(process.hrtime.bigint() - t0) / 1e6;
  console.log(JSON.stringify({ client: 'node', version: process.version, token: label, n: +n, mode, codes,
    first_err: firstErr, ms: Math.round(ms * 10) / 10, started: new Date().toISOString() }));
  s.close();
})();
