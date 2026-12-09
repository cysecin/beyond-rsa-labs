// Cookie lab re-run (6 Dec 2026): does a browser keep a cookie that holds one post-quantum login token?
// Chromium 159, Firefox 159 and WebKit 27.2 (Playwright 1.65.2), over HTTPS with a Secure cookie, and also over
// plain HTTP. The tokens are Lab 1x's seven-server tokens (tokens/jwt_*.txt). Usage, in the Playwright 1.65.2 image:
//   node cookie_test.js     (needs /pw/node_modules/playwright, tls.key and tls.crt in this folder)
const http = require('http'), https = require('https'), fs = require('fs');
const pw = require('/pw/node_modules/playwright');
const ALGS = ['ES256', 'ML-DSA-44', 'ML-DSA-65', 'ML-DSA-87', 'SLH-DSA-SHA2-128s'];
const tok = a => fs.readFileSync(`tokens/jwt_${a}.txt`, 'utf8').trim();
let last = '';
const handler = secure => (req, res) => {
  const u = new URL(req.url, 'http://x');
  if (u.pathname === '/set') {   // the server sets the token as a cookie, as a login callback would
    res.writeHead(200, { 'Set-Cookie': `id_token=${tok(u.searchParams.get('alg'))}; Path=/; HttpOnly; SameSite=Lax${secure ? '; Secure' : ''}`,
      'Content-Type': 'text/plain' });
    return res.end('set');
  }
  last = req.headers.cookie || '';
  res.writeHead(200, { 'Content-Type': 'text/plain' }); res.end('ok');
};
const s1 = https.createServer({ key: fs.readFileSync('tls.key'), cert: fs.readFileSync('tls.crt') }, handler(true)).listen(8443);
const s2 = http.createServer(handler(false)).listen(8099);
(async () => {
  const rows = ['browser,scheme,alg,token_bytes,cookie_name_plus_value_bytes,stored_by_browser,cookie_header_sent_back_bytes,console_messages'];
  for (const kind of ['chromium', 'firefox', 'webkit']) {
    const b = await pw[kind].launch();
    const name = { chromium: 'Chromium', firefox: 'Firefox', webkit: 'WebKit' }[kind];
    for (const [scheme, base] of [['https', 'https://127.0.0.1:8443'], ['http', 'http://127.0.0.1:8099']]) {
      for (const a of ALGS) {
        const ctx = await b.newContext({ ignoreHTTPSErrors: true }); const page = await ctx.newPage();
        const msgs = [];      // what the page's console showed (the user sees no console; a developer might)
        page.on('console', m => msgs.push(`${m.type()}: ${m.text()}`)); page.on('pageerror', e => msgs.push(`pageerror: ${e.message}`));
        last = '';
        await page.goto(`${base}/set?alg=${a}`); await page.goto(`${base}/check`);
        const c = (await ctx.cookies()).find(x => x.name === 'id_token');
        await page.waitForTimeout(300);
        const q = msgs.join(' | ').replace(/"/g, "'").slice(0, 300);
        rows.push(`${name} ${b.version()},${scheme},${a},${tok(a).length},${'id_token'.length + tok(a).length},${c ? 'yes' : 'no'},${last.length},"${q}"`);
        await ctx.close();
      }
    }
    await b.close();
  }
  s1.close(); s2.close();
  fs.mkdirSync('out', { recursive: true }); fs.writeFileSync('out/cookie_results.csv', rows.join('\n') + '\n');
  console.log(rows.join('\n'));
})();
