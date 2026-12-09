const pw = require('/pw/node_modules/playwright');
(async () => {
  for (const [name, port] of [['firefox', 18443], ['chromium', 18444], ['webkit', 18445]]) {
    const b = await pw[name].launch();
    const p = await (await b.newContext({ ignoreHTTPSErrors: true })).newPage();
    try { await p.goto(`https://127.0.0.1:${port}/`, { timeout: 6000 }); } catch (e) { }
    console.log(name, b.version()); await b.close();
  }
})();
