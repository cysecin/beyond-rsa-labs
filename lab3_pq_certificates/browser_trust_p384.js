// Lab #3 retest, P-384 CA chain. Lab #3, part 2: the browser trusts only the classical (ECDSA) server certificate, as today's public Web PKI does.
// --ignore-certificate-errors-spki-list makes Chromium accept that one lab certificate and nothing else.
// Port 8450 holds ECDSA + ML-DSA-65 with stock settings; port 8451 holds the same two with the server preferring classical.
const { chromium } = require('playwright'); const fs = require('fs');
const spki = fs.readFileSync('out_p384/ec_leaf_spki_sha256.txt', 'utf8').trim();
(async () => {
  const b = await chromium.launch({ args: ['--no-proxy-server', `--ignore-certificate-errors-spki-list=${spki}`] });
  const rows = ['port,setup,browser,result,detail'];
  for (const [port, setup] of [[8461, 'ECDSA (P-384 CAs) only'], [8470, 'ECDSA (P-384 CAs) + ML-DSA-65, stock'], [8471, 'ECDSA (P-384 CAs) + ML-DSA-65, classical first'], [8472, 'ECDSA (P-384 CAs) + ML-DSA-65, signature list only'], [8444, 'ML-DSA-65 only']]) {
    let result, detail = ''; const ctx = await b.newContext(); const p = await ctx.newPage();
    try { const r = await p.goto(`https://localhost:${port}/`, { timeout: 10000 }); const sd = await r.securityDetails();
      result = 'connected'; detail = `issuer=${sd.issuer}`; }
    catch (e) { result = 'failed'; detail = (e.message.match(/net::[A-Z_]+/) || [e.message.split('\n')[0]])[0]; }
    rows.push(`${port},${setup},Chromium ${b.version()},${result},${detail}`); await ctx.close();
  }
  fs.writeFileSync('out_p384/browser_trust.csv', rows.join('\n') + '\n'); console.log(rows.join('\n')); await b.close();
})();
