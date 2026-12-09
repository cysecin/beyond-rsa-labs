// Lab 8 sign-in at a real OpenID Connect provider (Authelia): authorization code flow with PKCE in Chromium, as the
// lab user, for one client (one signing algorithm); then the code is exchanged for tokens. Writes the ID token, the
// JWT access token and the provider's JWKS, and prints one JSON line with their sizes.
// Usage: node oidc8.js <client id> <out dir>   (the password comes from the LAB8_PASS environment variable)
const pw = require('playwright-core');
const crypto = require('crypto');
const fs = require('fs');
const [clientId, outDir] = process.argv.slice(2);
const AUTH = 'https://auth.lab8.test', CB = 'https://app.lab8.test/cb';
const b64u = b => b.toString('base64').replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
(async () => {
  const verifier = b64u(crypto.randomBytes(32));
  const challenge = b64u(crypto.createHash('sha256').update(verifier).digest());
  const state = b64u(crypto.randomBytes(12)), nonce = b64u(crypto.randomBytes(12));
  const browser = await pw.chromium.launch();
  const ctx = await browser.newContext({ ignoreHTTPSErrors: true });
  const page = await ctx.newPage();
  let redirected = null;
  // the redirect lands on the lab's NGINX at app.lab8.test; the code is read from that request's address
  page.on('request', r => { if (r.url().startsWith(CB)) redirected = r.url(); });
  const q = new URLSearchParams({ client_id: clientId, response_type: 'code', redirect_uri: CB,
    scope: 'openid profile email groups offline_access', state, nonce, code_challenge: challenge, code_challenge_method: 'S256' });
  const out = { client_id: clientId };
  try {
    await page.goto(`${AUTH}/api/oidc/authorization?${q}`, { waitUntil: 'networkidle', timeout: 30000 });
    await page.fill('#username-textfield', 'jane');
    await page.fill('#password-textfield', process.env.LAB8_PASS);
    await page.click('#sign-in-button');
    for (let i = 0; i < 100 && !redirected; i++) {
      await page.waitForTimeout(200);
      if (i === 15 && !redirected && page.url().includes('/consent/')) {
        await page.screenshot({ path: `${outDir}/consent-${clientId}.png` });
        out.consent_page = true;
        const b = page.getByRole('button', { name: /accept/i });
        if (await b.count()) await b.first().click();
      }
    }
    if (!redirected) throw new Error('no redirect; at ' + page.url());
    const code = new URL(redirected).searchParams.get('code');
    const tr = await ctx.request.post(`${AUTH}/api/oidc/token`, { form: { grant_type: 'authorization_code', code,
      redirect_uri: CB, client_id: clientId, code_verifier: verifier } });
    const body = await tr.text();
    out.token_status = tr.status();
    out.token_response_bytes = body.length;
    const t = JSON.parse(body);
    for (const k of ['id_token', 'access_token', 'refresh_token']) {
      if (!t[k]) continue;
      out[k + '_bytes'] = t[k].length;
      if (k !== 'refresh_token') fs.writeFileSync(`${outDir}/${clientId}.${k}.jwt`, t[k]);
      if (k !== 'refresh_token') out[k + '_header'] = JSON.parse(Buffer.from(t[k].split('.')[0], 'base64url').toString());
    }
    const jw = await ctx.request.get(`${AUTH}/jwks.json`);
    fs.writeFileSync(`${outDir}/jwks.json`, await jw.text());
  } catch (e) { out.err = e.message.split('\n')[0].slice(0, 300); }
  console.log(JSON.stringify(out));
  await browser.close();
})();
