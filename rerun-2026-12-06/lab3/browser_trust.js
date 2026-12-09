// Lab #3 re-run: the browser trusts only the classical (ECDSA) server key, as today's public Web PKI does.
// --ignore-certificate-errors-spki-list makes Chromium accept that one lab key and nothing else. A fresh profile for
// each setup. Chain: ECDSA P-384 root and intermediate, P-256 server key (gen_p384.sh). Server: NGINX 1.31.10.
const { chromium } = require('/pw/node_modules/playwright'); const fs = require('fs');
const spki = fs.readFileSync('/lab/out/ec_leaf_spki_sha256.txt', 'utf8').trim();
const setups = [[8461, 'ECDSA only'], [8470, 'ECDSA + ML-DSA-65, stock'],
  [8471, 'ECDSA + ML-DSA-65, server order, two signature algorithms (ecdsa_secp256r1_sha256:mldsa65)'],
  [8472, 'ECDSA + ML-DSA-65, two signature algorithms only'],
  [8473, 'ECDSA + ML-DSA-65, server order, four signature algorithms'], [8444, 'ML-DSA-65 only']];
(async () => {
  const b = await chromium.launch({ args: ['--no-proxy-server', `--ignore-certificate-errors-spki-list=${spki}`] });
  const rows = ['port,setup,browser,result,detail'];
  for (const [port, setup] of setups) {
    let result, detail = ''; const ctx = await b.newContext(); const p = await ctx.newPage();
    try {
      const r = await p.goto(`https://lab.test:${port}/`, { timeout: 15000 }); const sd = await r.securityDetails();
      result = 'connected'; detail = `issuer=${sd.issuer}`;
    } catch (e) { result = 'failed'; detail = (e.message.match(/net::[A-Z_]+/) || [e.message.split('\n')[0]])[0]; }
    rows.push(`${port},"${setup}",Chromium ${b.version()},${result},${detail}`); await ctx.close();
  }
  fs.writeFileSync('/lab/out/browser_trust.csv', rows.join('\n') + '\n'); console.log(rows.join('\n')); await b.close();
})();
