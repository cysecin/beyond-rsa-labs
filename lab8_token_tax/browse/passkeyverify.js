// Checks each passkey sign-in signature from passkey8.js with Node's own crypto (OpenSSL), not the browser's:
// the signed message is authenticatorData followed by SHA-256(clientDataJSON) (WebAuthn Level 3, section 6.3.3).
// Usage: node passkeyverify.js <dir with ES256.json, ML-DSA-44.json, ...>  -> CSV
const fs = require('fs'), crypto = require('crypto'), path = require('path');
const dir = process.argv[2];
const b = s => Buffer.from(s, 'base64url');
console.log('alg,cose,key_type,public_key_bytes,signature_bytes,verified,tampered_rejected');
for (const f of fs.readdirSync(dir).filter(f => f.endsWith('.json') && !f.startsWith('passkey')).sort()) {
  const j = JSON.parse(fs.readFileSync(path.join(dir, f)));
  if (!j.spki || !j.signature) { console.log(`${j.alg},${j.cose},,,,no data,`); continue; }
  const key = crypto.createPublicKey({ key: b(j.spki), format: 'der', type: 'spki' });
  const msg = Buffer.concat([b(j.assertionAuthenticatorData), crypto.createHash('sha256').update(b(j.clientDataJSON)).digest()]);
  const sig = b(j.signature);
  const hash = j.cose === -7 || j.cose === -257 ? 'sha256' : null;
  const ok = crypto.verify(hash, msg, key, sig);
  const bad = Buffer.from(msg); bad[bad.length - 1] ^= 1;
  const rejected = !crypto.verify(hash, bad, key, sig);
  const pub = key.export({ format: 'der', type: 'spki' }).length;
  console.log([j.alg, j.cose, key.asymmetricKeyType, pub, sig.length, ok, rejected].join(','));
}
console.error('node', process.version, 'openssl', process.versions.openssl);
