// Lab 8 browser client: opens https://<host>/ in a fresh browser, then makes N same-origin fetch() calls from that
// page (so they ride the page's connection), each with "Authorization: Bearer <token>" or no token, one after another
// (seq) or all at once (par). Prints one JSON line.
// Usage: node browse8.js <chromium|firefox|webkit> <page url> <token file|none> <n> <seq|par> <label> [extra browser args]
// The lab CA is not installed in the browsers, so certificate errors are ignored; that changes no request header.
const pw = require('playwright-core');
const fs = require('fs');
const [kind, url, tokfile, n, mode, label, ...args] = process.argv.slice(2);
const tok = tokfile === 'none' ? '' : fs.readFileSync(tokfile, 'utf8').trim();
(async () => {
  const browser = await pw[kind].launch(kind === 'chromium' ? { args } : {});
  const ctx = await browser.newContext({ ignoreHTTPSErrors: true });
  const page = await ctx.newPage();
  const out = { client: kind, version: browser.version(), token: label, n: +n, mode, url, started: new Date().toISOString() };
  try {
    const resp = await page.goto(url, { waitUntil: 'load', timeout: 20000 });
    out.page_status = resp && resp.status();
    out.page_proto = await page.evaluate(() => (performance.getEntriesByType('navigation')[0] || {}).nextHopProtocol || '');
    await page.waitForTimeout(300); // let the favicon request go first
    Object.assign(out, await page.evaluate(async ({ tok, n, mode }) => {
      const h = tok ? { Authorization: 'Bearer ' + tok } : {};
      const codes = {};
      let err = '';
      const one = async i => {
        try {
          const r = await fetch('/api/' + i, { headers: h });
          await r.text();
          codes[r.status] = (codes[r.status] || 0) + 1;
        } catch (e) { codes.error = (codes.error || 0) + 1; err = err || String(e); }
      };
      const t0 = performance.now();
      if (mode === 'par') await Promise.all([...Array(n).keys()].map(i => one(i + 1)));
      else for (let i = 1; i <= n; i++) await one(i);
      const ms = performance.now() - t0;
      const protos = {};
      for (const e of performance.getEntriesByType('resource')) protos[e.nextHopProtocol] = (protos[e.nextHopProtocol] || 0) + 1;
      return { codes, ms: Math.round(ms * 10) / 10, protos, first_err: err };
    }, { tok, n: +n, mode }));
  } catch (e) { out.err = e.message.split('\n')[0].slice(0, 300); }
  console.log(JSON.stringify(out));
  await browser.close();
})();
