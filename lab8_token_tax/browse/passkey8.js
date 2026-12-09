// Lab 8 passkey check: can Chromium's built-in virtual authenticator (DevTools Protocol, WebAuthn domain) make and use
// a passkey that signs with ML-DSA (COSE -48, -49, -50 from RFC 9964), and how big are the pieces a website gets back?
// No network: the page is served on localhost inside the container. Usage: node passkey8.js <out dir> -> one JSON line
// per algorithm, plus <out dir>/<alg>.json with the raw pieces (base64url) so the signatures can be checked offline.
const pw = require('playwright-core');
const http = require('http');
const fs = require('fs');
const outdir = process.argv[2] || '.';
const ALGS = [['ES256', -7], ['RS256', -257], ['EdDSA', -8], ['ML-DSA-44', -48], ['ML-DSA-65', -49], ['ML-DSA-87', -50]];
(async () => {
  const srv = http.createServer((q, r) => { r.setHeader('content-type', 'text/html'); r.end('<!doctype html><title>lab8</title>ok'); });
  await new Promise(ok => srv.listen(8088, '127.0.0.1', ok));
  const browser = await pw.chromium.launch();
  const ctx = await browser.newContext();
  const page = await ctx.newPage();
  await page.goto('http://localhost:8088/');
  const cdp = await ctx.newCDPSession(page);
  await cdp.send('WebAuthn.enable');
  for (const [name, alg] of ALGS) {
    const { authenticatorId } = await cdp.send('WebAuthn.addVirtualAuthenticator', { options: {
      protocol: 'ctap2', ctap2Version: 'ctap2_1', transport: 'internal', hasResidentKey: true,
      hasUserVerification: true, isUserVerified: true, automaticPresenceSimulation: true } });
    const r = await page.evaluate(async alg => {
      const b64 = buf => btoa(String.fromCharCode(...new Uint8Array(buf))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
      const out = {};
      try {
        const cred = await navigator.credentials.create({ publicKey: {
          rp: { name: 'lab8', id: 'localhost' }, user: { id: new Uint8Array(16).fill(7), name: 'jane', displayName: 'Jane' },
          challenge: crypto.getRandomValues(new Uint8Array(32)), pubKeyCredParams: [{ type: 'public-key', alg }],
          authenticatorSelection: { residentKey: 'required', userVerification: 'required' }, attestation: 'none' } });
        const a = cred.response;
        const spki = a.getPublicKey();
        Object.assign(out, { created: true, alg_returned: a.getPublicKeyAlgorithm(), credential_id_bytes: cred.rawId.byteLength,
          attestation_object_bytes: a.attestationObject.byteLength, authenticator_data_bytes: a.getAuthenticatorData().byteLength,
          client_data_bytes: a.clientDataJSON.byteLength, spki_bytes: spki ? spki.byteLength : null,
          registration_json_bytes: JSON.stringify(cred.toJSON()).length });
        out.raw = { attestationObject: b64(a.attestationObject), authenticatorData: b64(a.getAuthenticatorData()), spki: spki ? b64(spki) : null };
        const as = await navigator.credentials.get({ publicKey: { challenge: crypto.getRandomValues(new Uint8Array(32)),
          rpId: 'localhost', allowCredentials: [{ type: 'public-key', id: cred.rawId }], userVerification: 'required' } });
        Object.assign(out, { signed_in: true, signature_bytes: as.response.signature.byteLength,
          assertion_authenticator_data_bytes: as.response.authenticatorData.byteLength,
          assertion_client_data_bytes: as.response.clientDataJSON.byteLength, assertion_json_bytes: JSON.stringify(as.toJSON()).length });
        Object.assign(out.raw, { signature: b64(as.response.signature), assertionAuthenticatorData: b64(as.response.authenticatorData),
          clientDataJSON: b64(as.response.clientDataJSON) });
      } catch (e) { out.error = String(e); }
      return out;
    }, alg);
    await cdp.send('WebAuthn.removeVirtualAuthenticator', { authenticatorId });
    const raw = r.raw; delete r.raw;
    if (raw) fs.writeFileSync(`${outdir}/${name}.json`, JSON.stringify({ alg: name, cose: alg, ...raw }, null, 1));
    console.log(JSON.stringify({ alg: name, cose: alg, chromium: browser.version(), ...r }));
  }
  await browser.close(); srv.close();
})().catch(e => { console.error(e); process.exit(1); });
