// Lab 8 cookie check: does a browser keep an ID token in one cookie? Many web apps keep the signed-in session as the
// ID token in a cookie. The page at http://localhost:8089 sets cookie "id_token" from the server (Set-Cookie) to each
// real ID token from the lab identity provider and to filler values around 4,096 bytes, then asks the server what
// came back. No network; plain http on localhost, so no Secure flag (WebKit refuses Secure cookies there). Usage: node cookie8.js <dir with *.id_token.jwt>  -> one JSON line per browser and value
const pw = require('playwright-core');
const http = require('http');
const fs = require('fs');
const dir = process.argv[2];
const vals = {};
for (const f of fs.readdirSync(dir).filter(f => f.endsWith('.id_token.jwt')).sort()) vals[f.replace('.id_token.jwt', '')] = fs.readFileSync(`${dir}/${f}`, 'utf8').trim();
for (const n of [4095, 4096, 4097, 4100]) vals[`filler-${n}`] = 'a'.repeat(n - 'id_token'.length); // name + value = n bytes
let current = '';
const srv = http.createServer((q, r) => {
  if (q.url.startsWith('/set')) { r.setHeader('Set-Cookie', `id_token=${current}; Path=/; HttpOnly; SameSite=Lax`); r.end('set'); return; }
  if (q.url.startsWith('/clear')) { r.setHeader('Set-Cookie', 'id_token=; Path=/; Max-Age=0'); r.end('clear'); return; }
  const c = (q.headers.cookie || '').split('; ').find(x => x.startsWith('id_token=')) || '';
  r.setHeader('content-type', 'application/json'); r.end(JSON.stringify({ cookie_header_bytes: (q.headers.cookie || '').length, id_token_back_bytes: c ? c.length - 9 : 0 }));
});
(async () => {
  await new Promise(ok => srv.listen(8089, '127.0.0.1', ok));
  for (const kind of ['chromium', 'firefox', 'webkit']) {
    const browser = await pw[kind].launch();
    for (const [name, v] of Object.entries(vals)) {
      const ctx = await browser.newContext();
      const page = await ctx.newPage();
      current = v;
      await page.goto('http://localhost:8089/set');
      const stored = (await ctx.cookies()).find(c => c.name === 'id_token');
      await page.goto('http://localhost:8089/echo');
      const back = JSON.parse(await page.textContent('body'));
      console.log(JSON.stringify({ browser: kind, version: browser.version(), value: name, name_plus_value_bytes: 8 + v.length,
        stored: !!stored, stored_value_bytes: stored ? stored.value.length : 0, ...back }));
      await ctx.close();
    }
    await browser.close();
  }
  srv.close();
})().catch(e => { console.error(e); process.exit(1); });
