const { chromium } = require('playwright-core');
(async () => {
  const b = await chromium.launch(); const c = await b.newContext({ ignoreHTTPSErrors: true }); const p = await c.newPage();
  p.on('console', m => console.log('console', m.type(), m.text().slice(0, 200)));
  p.on('requestfailed', r => console.log('failed', r.url(), r.failure()?.errorText));
  p.on('response', r => { if (r.status() >= 400) console.log('http', r.status(), r.url()); });
  await p.goto('https://admin.bank.test/', { waitUntil: 'networkidle', timeout: 40000 }).catch(e => console.log('goto', e.message.split('\n')[0]));
  console.log('url', p.url());
  console.log((await p.content()).slice(0, 600));
  await b.close();
})();
