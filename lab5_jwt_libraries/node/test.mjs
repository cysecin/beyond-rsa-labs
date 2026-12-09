// Lab #5 (Node.js 24): can each JWT library verify the ML-DSA-65 token? The ES256 token is the control.
import fs from 'node:fs'; import { createRequire } from 'node:module'; const require = createRequire(import.meta.url);
const K = a => ({ tok: fs.readFileSync(`../keys/${a}.jwt`, 'utf8'), pem: fs.readFileSync(`../keys/${a}.pub.pem`, 'utf8'), jwk: JSON.parse(fs.readFileSync(`../keys/${a}.pub.jwk.json`, 'utf8')) });
const ver = n => require(`${n}/package.json`).version;
const rows = [];
const tamper = tok => { const [h, p, s] = tok.split('.'); const i = s.length >> 1; return [h, p, s.slice(0, i) + (s[i] !== 'A' ? 'A' : 'B') + s.slice(i + 1)].join('.'); };
async function t(lib, alg, fn, bad) { let r; try { const k = K(alg); if (bad) k.tok = tamper(k.tok); await fn(k); r = 'verified'; } catch (e) { r = 'failed: ' + String(e.message || e).split('\n')[0].slice(0, 110); } rows.push([`Node.js ${process.versions.node}`, lib, ver(lib), alg + (bad ? ' tampered' : ''), r]); }
const jose = await import('jose');
for (const [alg, bad] of [['ES256', false], ['ML-DSA-65', false], ['ML-DSA-65', true]]) {
  await t('jose', alg, async k => { const key = await jose.importJWK(k.jwk, alg); await jose.jwtVerify(k.tok, key, { algorithms: [alg] }); }, bad);
  await t('jsonwebtoken', alg, async k => { require('jsonwebtoken').verify(k.tok, k.pem, { algorithms: [alg] }); }, bad);
  await t('fast-jwt', alg, async k => { const { createVerifier } = require('fast-jwt'); createVerifier({ key: k.pem, algorithms: [alg] })(k.tok); }, bad);
}
fs.writeFileSync('../out/node.csv', rows.map(r => r.map(x => `"${String(x).replace(/"/g, "'")}"`).join(',')).join('\n') + '\n');
for (const r of rows) console.log(r.join(' | '));
