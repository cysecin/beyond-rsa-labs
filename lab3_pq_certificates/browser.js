// Lab #3: can Chromium connect to a server whose only certificate is post-quantum? And to the dual-certificate server?
// Trust errors are switched off on purpose: this tests whether the handshake itself can complete. The lab server's ports
// are published on 127.0.0.1 (Chromium here reaches loopback directly), so the name is localhost, not lab.test.
const { chromium } = require('playwright'); const fs = require('fs');
const ip = process.argv[2];
const ports = [[8441, 'EC-P256'], [8442, 'RSA-2048'], [8443, 'ML-DSA-44'], [8444, 'ML-DSA-65'], [8445, 'ML-DSA-87'], [8450, 'dual EC-P256 + ML-DSA-65']];
(async () => {
  const b = await chromium.launch({ args: ['--no-proxy-server', '--ignore-certificate-errors'] });
  const ctx = await b.newContext({ ignoreHTTPSErrors: true }); const p = await ctx.newPage();
  const rows = ['port,cert,browser,result,detail'];
  for (const [port, cert] of ports) {
    let result, detail = '';
    try {
      const r = await p.goto(`https://localhost:${port}/`, { timeout: 10000 });
      const sd = await r.securityDetails();
      result = 'connected'; detail = `${sd.protocol} issuer=${sd.issuer}`;
    } catch (e) { result = 'failed'; detail = (e.message.match(/net::[A-Z_]+/) || [e.message.split('\n')[0]])[0]; }
    rows.push(`${port},${cert},Chromium ${b.version()},${result},${detail}`);
  }
  fs.writeFileSync('out/browser.csv', rows.join('\n') + '\n'); console.log(rows.join('\n')); await b.close();
})();
