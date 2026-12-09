// Browser run (6 Dec 2026): Chromium signs in at login.lab.test, which sets a session split into cookies under
// 4,096 B, then opens each server on the lab network over HTTP/1.1. Records how many chunks the browser kept, the size
// of the one Cookie header it built, and each server's answer. Runs in mcr.microsoft.com/playwright on the lab network.
const { chromium } = require('/pw/node_modules/playwright');
const fs = require('fs');
const SERVERS = (process.env.SERVERS || 'nginx httpd haproxy envoy caddy node tomcat nginx130 haproxy34 node24').split(' ');
const SCEN = ['pair:ES256', 'pair:ML-DSA-44', 'one:ML-DSA-65', 'one:ML-DSA-87', 'pair:ML-DSA-65', 'pair:ML-DSA-87'];
(async () => {
  const browser = await chromium.launch();
  const rows = [['scenario', 'session_bytes', 'chunks_set', 'largest_cookie_name_value_bytes', 'chunks_kept',
                 'cookie_header_value_bytes', 'cookie_header_line_bytes', 'server', 'status']];
  for (const s of SCEN) {
    const ctx = await browser.newContext(); const page = await ctx.newPage();
    const info = await (await page.goto(`http://login.lab.test:8080/login?s=${encodeURIComponent(s)}`)).json();
    const kept = (await ctx.cookies()).filter(c => c.name.startsWith('session.')).length;
    const echo = await (await page.goto('http://login.lab.test:8080/echo')).json();
    for (const srv of SERVERS) {
      let status;
      try { const r = await page.goto(`http://${srv}.lab.test:8080/`, { timeout: 20000 }); status = r ? r.status() : 'no response'; }
      catch (e) { status = 'error: ' + e.message.split('\n')[0].replace(/,/g, ' '); }
      rows.push([s, info.valueBytes, info.chunks, info.largestSetCookieNameValue, kept, echo.cookieHeaderBytes,
                 echo.cookieHeaderBytes ? echo.cookieHeaderBytes + 10 : 0, srv, status]);
    }
    await ctx.close();
  }
  fs.writeFileSync(process.env.OUT, rows.map(r => r.join(',')).join('\n') + '\n');
  console.log(`Chromium ${browser.version()} via Playwright ${require('/pw/node_modules/playwright/package.json').version}`);
  await browser.close();
})();
