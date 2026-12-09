// Lab 6 "accounts" web app (Node). Behind its Envoy sidecar on 127.0.0.1:3000.
// Login = OpenID Connect code flow with Keycloak; the code is exchanged on the back channel (TLS to Keycloak);
// sessions live in Valkey (TLS). The payment form posts to /api/payments, which Kong sends to the payments service.
const http = require('http');
const crypto = require('crypto');
const { createClient } = require('redis');

const KC_PUBLIC = process.env.KC_PUBLIC;          // https://login.bank.test/realms/bank
const KC_BACK = process.env.KC_BACK;              // https://login.inside.bank.test:8443/realms/bank
const SITE = process.env.SITE;                    // https://www.bank.test
const CLIENT_ID = 'web', CLIENT_SECRET = process.env.KC_SECRET;

const valkey = createClient({ url: process.env.VALKEY_URL, socket: { tls: true, servername: 'valkey.data.bank.test' } });
valkey.on('error', e => console.error('valkey', e.message));

const page = (title, body) => `<!doctype html><html><head><meta charset=utf-8><title>${title}</title></head><body>${body}</body></html>`;
const cookies = req => Object.fromEntries((req.headers.cookie || '').split(';').map(c => c.trim().split('=')).filter(p => p.length === 2));

async function handle(req, res) {
  const url = new URL(req.url, SITE);
  if (url.pathname === '/health') return res.end('ok');
  if (url.pathname === '/login') {
    const q = new URLSearchParams({ client_id: CLIENT_ID, response_type: 'code', scope: 'openid', redirect_uri: SITE + '/callback', state: crypto.randomUUID() });
    res.writeHead(302, { Location: `${KC_PUBLIC}/protocol/openid-connect/auth?${q}` }); return res.end();
  }
  if (url.pathname === '/callback') {
    const r = await fetch(`${KC_BACK}/protocol/openid-connect/token`, {
      method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ grant_type: 'authorization_code', code: url.searchParams.get('code') || '', redirect_uri: SITE + '/callback', client_id: CLIENT_ID, client_secret: CLIENT_SECRET })
    });
    const tok = await r.json();
    if (!tok.access_token) { res.writeHead(401); return res.end(page('Login failed', '<h1>Login failed</h1>')); }
    const claims = JSON.parse(Buffer.from(tok.access_token.split('.')[1], 'base64url'));
    const sid = crypto.randomBytes(24).toString('base64url');
    await valkey.set('session:' + sid, JSON.stringify({ user: claims.preferred_username, at: Date.now() }), { EX: 3600 });
    res.writeHead(302, { Location: '/', 'Set-Cookie': `sid=${sid}; Path=/; Secure; HttpOnly; SameSite=Lax` }); return res.end();
  }
  if (url.pathname === '/admin') {
    return res.end(page('Admin', `<h1 id=admin>Admin console</h1><p>Signed in through Authelia as ${req.headers['remote-user'] || '?'}</p>`));
  }
  const sid = cookies(req).sid;
  const s = sid ? await valkey.get('session:' + sid) : null;
  if (!s) return res.end(page('Bank', '<h1>Test Bank</h1><a id=login href="/login">Log in</a>'));
  const { user } = JSON.parse(s);
  res.end(page('Bank', `<h1 id=welcome>Welcome, ${user}</h1>
<form id=pay method=post action="/api/payments"><input name=to value="ACME Supplies"><input name=amount value="125.50"><button id=send>Send payment</button></form>`));
}

valkey.connect().then(() => {
  http.createServer((q, s) => handle(q, s).catch(e => { console.error(e); s.writeHead(500); s.end('error'); })).listen(3000, '127.0.0.1');
  console.log('accounts listening on 127.0.0.1:3000, node', process.version, 'openssl', process.versions.openssl);
});
