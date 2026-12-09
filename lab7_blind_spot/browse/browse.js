// Lab 7 browser client: fetches each URL in a fresh browser context (no connection reuse) and prints one JSON line
// per fetch. Usage: node browse.js <chromium|firefox> <on|off> <tests.json>
// tests.json: [{"url": "https://allowed.lab.test:8441/", "proxy": "http://172.29.27.20:3141"?, "tag": "..."}]
// Post-quantum off: Chromium --disable-features=PostQuantumKeyAgreement; Firefox security.tls.enable_kyber=false.
// The lab CA is not installed in the browsers, so certificate errors are ignored; the answer text tells which server
// answered. That changes nothing in the ClientHello.
const pw = require('playwright-core');
const fs = require('fs');
const [kind, pq, file] = process.argv.slice(2);
const tests = JSON.parse(fs.readFileSync(file, 'utf8'));
(async () => {
  const opts = kind === 'chromium'
    ? { args: pq === 'off' ? ['--disable-features=PostQuantumKeyAgreement'] : [] }
    : { firefoxUserPrefs: { 'security.tls.enable_kyber': pq === 'on' } };
  const browser = await pw[kind].launch(opts);
  const version = browser.version();
  for (const t of tests) {
    const out = { client: kind, version, pq, url: t.url, proxy: t.proxy, tag: t.tag, started: new Date().toISOString() };
    const t0 = Date.now();
    const ctx = await browser.newContext({ ignoreHTTPSErrors: true, ...(t.proxy ? { proxy: { server: t.proxy } } : {}) });
    try {
      const page = await ctx.newPage();
      const resp = await page.goto(t.url, { timeout: Number(process.env.NAV_TIMEOUT || 8000), waitUntil: 'load' });
      out.status = resp ? resp.status() : null;
      out.answer = (await page.evaluate(() => document.body ? document.body.innerText : '')).trim().slice(0, 200);
      out.ok = out.status === 200 && out.answer.startsWith('upstream');
    } catch (e) {
      out.ok = false;
      out.err = e.message.split('\n')[0].slice(0, 200);
    }
    out.ms = Date.now() - t0;
    await ctx.close();
    console.log(JSON.stringify(out));
    if (t.gap_ms) await new Promise(r => setTimeout(r, t.gap_ms));
  }
  await browser.close();
})();
