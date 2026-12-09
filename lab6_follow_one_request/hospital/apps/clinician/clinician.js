// Lab 6 hospital path: the clinician's browser (Playwright Chromium). Signs in to the portal through Keycloak, opens
// the patient page (records, lab results, image preview from the PACS) and reloads it every 10 s for the session, as a
// clinician waiting for results does. The test CA is not installed in the browser, so certificate errors are ignored;
// that changes nothing in the key exchange. Test-only password.
const { chromium } = require('playwright-core');
const SECONDS = Number(process.env.SESSION_SECONDS || 45);
(async () => {
  const out = { views: [] };
  const browser = await chromium.launch();
  try {
    const page = await (await browser.newContext({ ignoreHTTPSErrors: true })).newPage();
    await page.goto('https://portal.clinic.hospital.test:8443/');
    await page.fill('#username', 'dr.lee');
    await page.fill('#password', 'Lab6-clinician-pass');
    await page.click('#kc-login');
    await page.waitForURL(/\/patient\//, { timeout: 30000 });
    out.signed_in = true;
    const t0 = Date.now();
    for (;;) {
      await page.waitForLoadState('networkidle');
      const v = await page.evaluate(() => ({ // read the page as it stands (locators would wait for missing elements)
        patient: document.querySelector('#name')?.textContent || null,
        vitals: document.querySelectorAll('tr.vital').length,
        labs: document.querySelectorAll('tr.lab').length,
        image_px: document.querySelector('img#study')?.naturalWidth || 0,
        error: document.querySelector('#error')?.textContent || null,
      }));
      out.views.push({ s: Math.round((Date.now() - t0) / 1000), ...v });
      if (Date.now() - t0 > SECONDS * 1000) break;
      await page.waitForTimeout(10000);
      await page.reload();
    }
    out.browser = `chromium ${browser.version()}`;
  } catch (e) {
    out.error = e.message.split('\n')[0];
  }
  await browser.close();
  console.log(JSON.stringify(out));
})();
