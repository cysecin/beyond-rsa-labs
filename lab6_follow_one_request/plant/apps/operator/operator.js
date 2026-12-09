// Lab 6 plant: the operator's browser (Playwright Chromium). Signs in to Grafana, opens the plant dashboard (which
// makes Grafana query the historian), then opens the Node-RED screen. Prints one JSON line.
// Certificate errors are ignored because the lab uses its own test CA (Chromium does not read NODE_EXTRA_CA_CERTS);
// that does not change the key exchange.
const { chromium } = require('playwright-core');
(async () => {
  const out = { browser: 'chromium' };
  const b = await chromium.launch();
  const ctx = await b.newContext({ ignoreHTTPSErrors: true });
  const page = await ctx.newPage();
  try {
    await page.goto('https://grafana.ops.plant.test:3000/login', { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.fill('input[name="user"]', 'admin');
    await page.fill('input[name="password"]', process.env.GF_PASS);
    await page.click('button[type="submit"]');
    await page.waitForURL(u => !u.toString().includes('/login'), { timeout: 30000 });
    await page.goto('https://grafana.ops.plant.test:3000/d/plant/plant?orgId=1&from=now-15m&to=now', { waitUntil: 'networkidle', timeout: 60000 });
    out.grafana = { title: await page.title(), panels: await page.locator('[data-viz-panel-key], .react-grid-item').count() };
    await page.waitForTimeout(4000);
    await page.reload({ waitUntil: 'networkidle' });
    out.grafana.noData = await page.getByText('No data').count();
  } catch (e) { out.grafana_error = String(e).slice(0, 200); }
  try {
    await page.goto('https://nodered.ops.plant.test:1880/', { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.waitForSelector('#red-ui-header, #red-ui-workspace', { timeout: 60000 });
    out.nodered = { title: await page.title() };
  } catch (e) { out.nodered_error = String(e).slice(0, 200); }
  await b.close();
  console.log(JSON.stringify(out));
})();
