// Lab 6 visitors: each browser logs in (Keycloak), sends a payment, then opens the admin console (Authelia).
// Certificate errors are ignored because the lab uses its own test CA; that does not change the key exchange.
const { chromium, firefox, webkit } = require('playwright-core');
const USER = 'alice', PASS = process.env.ALICE_PASS;
const only = (process.env.BROWSERS || 'chromium,firefox,webkit').split(',');

async function journey(name, type) {
  const browser = await type.launch({ headless: true });
  const ctx = await browser.newContext({ ignoreHTTPSErrors: true });
  const page = await ctx.newPage();
  const t0 = Date.now();
  const out = { browser: name, version: browser.version() };
  try {
    await page.goto('https://www.bank.test/', { waitUntil: 'load' });
    await page.click('#login');
    await page.waitForSelector('#username', { timeout: 30000 });
    await page.fill('#username', USER);
    await page.fill('#password', PASS);
    await Promise.all([page.waitForURL('https://www.bank.test/**', { timeout: 30000 }), page.click('#kc-login')]);
    out.login = (await page.textContent('#welcome')).trim();
    await Promise.all([page.waitForSelector('#done', { timeout: 30000 }), page.click('#send')]);
    out.payment = (await page.textContent('#done')).trim();
    await page.goto('https://admin.bank.test/admin', { waitUntil: 'load' });
    await page.waitForSelector('#username-textfield', { timeout: 30000 });
    await page.fill('#username-textfield', USER);
    await page.fill('#password-textfield', PASS);
    await Promise.all([page.waitForURL('https://admin.bank.test/admin', { timeout: 30000 }), page.click('#sign-in-button')]);
    out.admin = (await page.textContent('#admin', { timeout: 30000 })).trim();
  } catch (e) {
    out.error = e.message.split('\n')[0];
    await page.screenshot({ path: `/out/${name}-error.png` }).catch(() => {});
  }
  out.seconds = (Date.now() - t0) / 1000;
  await browser.close();
  return out;
}

(async () => {
  const types = { chromium, firefox, webkit };
  for (const n of only) console.log(JSON.stringify(await journey(n, types[n])));
})();
