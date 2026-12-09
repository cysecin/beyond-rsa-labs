// CysecIn PQC 2027 Research, Lab #1 extended: does a browser keep a cookie that holds one post-quantum token?
// Needs Node and Playwright with Chromium. Usage: node cookie_test.js   (reads the test tokens ./jwt_*.txt)
const http = require('http'), fs = require('fs'), { chromium } = require('playwright');
const ALGS = ['ES256', 'ML-DSA-44', 'ML-DSA-65', 'ML-DSA-87', 'SLH-DSA-SHA2-128s'];
const tok = a => fs.readFileSync(`jwt_${a}.txt`, 'utf8').trim();
let lastCookieHeader = '';
const srv = http.createServer((req, res) => {
  const u = new URL(req.url, 'http://x');
  if (u.pathname === '/set') {   // the server sets the token as a cookie, as a login callback would
    res.writeHead(200, { 'Set-Cookie': `id_token=${tok(u.searchParams.get('alg'))}; Path=/; HttpOnly; SameSite=Lax`, 'Content-Type': 'text/plain' });
    return res.end('set');
  }
  lastCookieHeader = req.headers.cookie || '';
  res.writeHead(200, { 'Content-Type': 'text/plain' }); res.end('ok');
}).listen(8099, async () => {
  const browser = await chromium.launch();
  const rows = ['browser,alg,cookie_name_plus_value_bytes,stored_by_browser,sent_back_bytes'];
  for (const a of ALGS) {
    const ctx = await browser.newContext(); const page = await ctx.newPage();
    await page.goto(`http://127.0.0.1:8099/set?alg=${a}`); await page.goto('http://127.0.0.1:8099/check');
    const c = (await ctx.cookies()).find(x => x.name === 'id_token');
    rows.push(`Chromium ${browser.version()},${a},${'id_token'.length + tok(a).length},${c ? 'yes' : 'no'},${lastCookieHeader.length}`);
    await ctx.close();
  }
  await browser.close(); srv.close();
  fs.mkdirSync('out', { recursive: true }); fs.writeFileSync('out/cookie_results.csv', rows.join('\n') + '\n');
  console.log(rows.join('\n'));
});
