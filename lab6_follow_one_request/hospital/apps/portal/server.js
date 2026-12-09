// Lab 6 hospital path: the clinician portal (Node 24, no packages). It signs the clinician in with Keycloak
// (OpenID Connect authorization code flow) and builds the patient page from HAPI FHIR (records), the Microsoft FHIR
// server (lab results that arrive through Mirth) and the PACS (DICOMweb), all over HTTPS. The browser loads the image
// preview straight from the PACS. Hosts on the clinic network end in .clinic.hospital.test, those the portal calls
// on the applications network in .apps.hospital.test. Test-only client secret. Every patient detail is made up.
const https = require('node:https');
const fs = require('node:fs');
const crypto = require('node:crypto');

const SELF = 'https://portal.clinic.hospital.test:8443';
const KC_FRONT = 'https://keycloak.clinic.hospital.test:8443/realms/hospital/protocol/openid-connect';
const KC_BACK = 'https://keycloak.apps.hospital.test:8443/realms/hospital/protocol/openid-connect';
const HAPI = 'https://hapi.apps.hospital.test:8443/fhir';
const MSFHIR = 'https://fhir.apps.hospital.test:8443';
const PACS = 'https://pacs.apps.hospital.test:8042';
const PACS_FRONT = 'https://pacs.clinic.hospital.test:8042';
const SECRET = process.env.CLIENT_SECRET || 'lab6-portal-client-secret';
const sessions = new Map();
const log = (...a) => console.log(new Date().toISOString(), ...a);

async function call(url, opt = {}) {
  const r = await fetch(url, { ...opt, headers: { accept: 'application/fhir+json, application/json', ...(opt.headers || {}) } });
  const text = await r.text();
  if (!r.ok) throw new Error(`${opt.method || 'GET'} ${url}: ${r.status} ${text.slice(0, 200)}`);
  return text ? JSON.parse(text) : {};
}
const put = (url, body) => call(url, { method: 'PUT', body: JSON.stringify(body), headers: { 'content-type': 'application/fhir+json' } });

const patient = { resourceType: 'Patient', id: 'p1', identifier: [{ system: 'urn:lab6:mrn', value: 'p1' }],
  name: [{ family: 'Patient', given: ['Test'] }], gender: 'female', birthDate: '1970-01-01' };
const vitals = { resourceType: 'Observation', id: 'vitals-p1', status: 'final', subject: { reference: 'Patient/p1' },
  category: [{ coding: [{ system: 'http://terminology.hl7.org/CodeSystem/observation-category', code: 'vital-signs' }] }],
  code: { coding: [{ system: 'http://loinc.org', code: '8867-4', display: 'Heart rate' }] },
  effectiveDateTime: '2026-12-05T08:00:00Z', valueQuantity: { value: 72, unit: '/min', system: 'http://unitsofmeasure.org', code: '/min' } };

async function seed() { // the records the session reads: one made-up patient in each FHIR server
  for (;;) {
    try {
      await put(`${HAPI}/Patient/p1`, patient);
      await put(`${HAPI}/Observation/vitals-p1`, vitals);
      await put(`${MSFHIR}/Patient/p1`, patient);
      log('records seeded'); return;
    } catch (e) { log('seed waiting:', e.message.slice(0, 120)); await new Promise((r) => setTimeout(r, 5000)); }
  }
}

function page(res, code, html, headers = {}) {
  res.writeHead(code, { 'content-type': 'text/html; charset=utf-8', ...headers });
  res.end(`<!doctype html><meta charset="utf-8"><title>Clinician portal (lab)</title>${html}`);
}
const cookie = (req) => (/(?:^|;\s*)sid=([^;]+)/.exec(req.headers.cookie || '') || [])[1];

async function patientPage(res, token) {
  const auth = { headers: { authorization: `Bearer ${token}` } };
  const [p, vit, labs, studies, inst] = await Promise.all([
    call(`${HAPI}/Patient/p1`, auth),
    call(`${HAPI}/Observation?subject=Patient/p1`, auth),
    call(`${MSFHIR}/Observation?subject=Patient/p1`, auth),
    call(`${PACS}/dicom-web/studies?PatientID=p1`, { headers: { accept: 'application/dicom+json' } }),
    call(`${PACS}/tools/find`, { method: 'POST', body: JSON.stringify({ Level: 'Instance', Query: { PatientID: 'p1' } }) }),
  ]);
  const row = (o, cls) => `<tr class="${cls}"><td>${o.resource.code.coding[0].display}</td><td>${o.resource.valueQuantity.value} ${o.resource.valueQuantity.unit}</td></tr>`;
  const img = inst.length ? `<img id="study" width="256" height="256" src="${PACS_FRONT}/instances/${inst[0]}/preview">` : '<p id="noimage">No images yet</p>';
  page(res, 200, `<h1 id="name">${p.name[0].given[0]} ${p.name[0].family}</h1>
<h2>Vital signs (HAPI FHIR)</h2><table>${(vit.entry || []).map((o) => row(o, 'vital')).join('')}</table>
<h2>Lab results (Microsoft FHIR server, via Mirth)</h2><table>${(labs.entry || []).map((o) => row(o, 'lab')).join('')}</table>
<h2>Imaging (PACS): ${studies.length} study</h2>${img}`);
}

const server = https.createServer({
  cert: fs.readFileSync('/certs/hospital-chain.crt'), key: fs.readFileSync('/certs/hospital.key'),
}, async (req, res) => {
  const url = new URL(req.url, SELF);
  try {
    if (url.pathname === '/callback') {
      const body = new URLSearchParams({ grant_type: 'authorization_code', code: url.searchParams.get('code') || '',
        redirect_uri: `${SELF}/callback`, client_id: 'portal', client_secret: SECRET });
      const tok = await call(`${KC_BACK}/token`, { method: 'POST', body, headers: { 'content-type': 'application/x-www-form-urlencoded' } });
      const sid = crypto.randomBytes(16).toString('hex');
      sessions.set(sid, tok.access_token);
      log('clinician signed in');
      return page(res, 302, '', { location: '/patient/p1', 'set-cookie': `sid=${sid}; Secure; HttpOnly; Path=/` });
    }
    const token = sessions.get(cookie(req));
    if (!token) {
      const q = new URLSearchParams({ client_id: 'portal', response_type: 'code', scope: 'openid', redirect_uri: `${SELF}/callback`,
        state: crypto.randomBytes(8).toString('hex') });
      return page(res, 302, '', { location: `${KC_FRONT}/auth?${q}` });
    }
    if (url.pathname.startsWith('/patient/')) return await patientPage(res, token);
    return page(res, 302, '', { location: '/patient/p1' });
  } catch (e) {
    log('error', e.message);
    page(res, 502, `<p id="error">${e.message.replace(/</g, '&lt;')}</p>`);
  }
});
server.listen(8443, () => { log('portal up on 8443'); seed(); });
