// Lab #3 re-run: can Chromium complete a TLS handshake with each certificate chain? Trust errors are switched off on
// purpose: this tests the handshake itself, not trust. Server: lab.test (NGINX 1.31.10) on the lab's Docker network.
const { chromium } = require('/pw/node_modules/playwright'); const fs = require('fs');
const ports = [[8461, 'ECDSA P-384 CAs'], [8441, 'EC-P256'], [8442, 'RSA-2048'], [8443, 'ML-DSA-44'], [8444, 'ML-DSA-65'],
  [8445, 'ML-DSA-87'], [8470, 'dual ECDSA (P-384 CAs) + ML-DSA-65, stock']];
(async () => {
  const b = await chromium.launch({ args: ['--no-proxy-server', '--ignore-certificate-errors'] });
  const rows = ['port,chain,browser,result,detail'];
  for (const [port, chain] of ports) {
    let result, detail = ''; const ctx = await b.newContext({ ignoreHTTPSErrors: true }); const p = await ctx.newPage();
    try {
      const r = await p.goto(`https://lab.test:${port}/`, { timeout: 15000 });
      const sd = await r.securityDetails();
      result = 'connected'; detail = `${sd.protocol} issuer=${sd.issuer}`;
    } catch (e) { result = 'failed'; detail = (e.message.match(/net::[A-Z_]+/) || [e.message.split('\n')[0]])[0]; }
    rows.push(`${port},${chain},Chromium ${b.version()},${result},${detail}`); await ctx.close();
  }
  fs.writeFileSync('/lab/out/browser.csv', rows.join('\n') + '\n'); console.log(rows.join('\n')); await b.close();
})();
