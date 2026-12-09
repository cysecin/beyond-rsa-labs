// Lab #3 re-run: record what Chromium asks for. One visit to an OpenSSL s_server started with -trace (hello.lab.test),
// which prints the ClientHello, including the order of Chromium's signature algorithms and key exchange groups.
const { chromium } = require('/pw/node_modules/playwright');
(async () => {
  const b = await chromium.launch({ args: ['--no-proxy-server', '--ignore-certificate-errors'] });
  const p = await (await b.newContext({ ignoreHTTPSErrors: true })).newPage();
  try { await p.goto('https://hello.lab.test:8499/', { timeout: 15000 }); console.log('visited'); }
  catch (e) { console.log('visit ended: ' + e.message.split('\n')[0]); }
  console.log(`Chromium ${b.version()}`); await b.close();
})();
