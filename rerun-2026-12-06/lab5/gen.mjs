// CysecIn PQC research, Lab #5: make one ES256 token (the control) and one ML-DSA-65 token with the same claims,
// with Node.js 24 (OpenSSL 3.5). Writes the tokens and the public keys (PEM and JWK) to ./keys for every library test.
import crypto from 'node:crypto'; import fs from 'node:fs';
const b64u = b => Buffer.from(b).toString('base64url');
const payload = { iss: 'https://login.example.com', sub: '248289761001', aud: 's6BhdRkqt3', exp: 1830000000, iat: 1796342400, name: 'Jane Doe' };
fs.mkdirSync('keys', { recursive: true });
function make(alg, type, signFn) {
  const { publicKey, privateKey } = crypto.generateKeyPairSync(type, type === 'ec' ? { namedCurve: 'P-256' } : undefined);
  const input = b64u(JSON.stringify({ alg, typ: 'JWT', kid: 'lab5' })) + '.' + b64u(JSON.stringify(payload));
  const sig = signFn(Buffer.from(input), privateKey);
  const tok = input + '.' + b64u(sig);
  // self-check with Node before handing it to the libraries
  const ok = type === 'ec' ? crypto.verify('sha256', Buffer.from(input), { key: publicKey, dsaEncoding: 'ieee-p1363' }, sig) : crypto.verify(null, Buffer.from(input), publicKey, sig);
  if (!ok) throw new Error('self-check failed ' + alg);
  fs.writeFileSync(`keys/${alg}.jwt`, tok);
  fs.writeFileSync(`keys/${alg}.pub.pem`, publicKey.export({ type: 'spki', format: 'pem' }));
  let jwk; try { jwk = publicKey.export({ format: 'jwk' }); } catch (e) { jwk = { error: e.message }; }
  if (alg !== 'ES256' && (!jwk || jwk.error)) {   // build the IETF "AKP" key by hand from the raw public key if Node cannot
    const der = publicKey.export({ type: 'spki', format: 'der' }); jwk = { kty: 'AKP', alg, pub: b64u(der.subarray(der.length - 1952)) };
  }
  if (alg !== 'ES256') { jwk.alg = alg; }
  fs.writeFileSync(`keys/${alg}.pub.jwk.json`, JSON.stringify(jwk));
  console.log(alg, 'token bytes', tok.length, 'signature bytes', sig.length, 'jwk', JSON.stringify(jwk).slice(0, 60));
}
make('ES256', 'ec', (d, k) => crypto.sign('sha256', d, { key: k, dsaEncoding: 'ieee-p1363' }));
make('ML-DSA-65', 'ml-dsa-65', (d, k) => crypto.sign(null, d, k));
