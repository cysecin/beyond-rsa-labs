#!/usr/bin/env node
// CysecIn Lab 9 listener: records the first message each browser or app sends when it opens a
// secure connection (the TLS ClientHello), before any certificate check, so a self-signed certificate is enough.
// One port per app under test, so every row names its own client. It then answers like a modern server and reads,
// from its own reply, which key exchange the two sides agreed on, even when the client refuses the certificate.
//
//   node hellomirror.mjs --cert private/cert.pem --key private/key.pem --map ports.csv --out results
//
// Writes results/hellos.csv (one row per connection) and results/hellos.jsonl (every field, and the hello in hex).
// Node 22.20+ (OpenSSL 3.5) lets the server agree on X25519MLKEM768; on an older Node it says so at start.
// It only listens and writes those two files: it sends nothing anywhere and keeps no page content or passwords.
import net from 'node:net';
import tls from 'node:tls';
import fs from 'node:fs';
import path from 'node:path';
import { Duplex } from 'node:stream';

const arg = (k, d) => { const i = process.argv.indexOf('--' + k); return i > 0 && process.argv[i + 1] ? process.argv[i + 1] : d; };
const CERT = arg('cert', 'private/cert.pem'), KEY = arg('key', 'private/key.pem'), MAP = arg('map', 'ports.csv');
const OUT = arg('out', 'results'), HOST = arg('host', '0.0.0.0');

// ------------------------------------------------------------------------------------------------ names
const GROUPS = {
  0x0017: 'P-256', 0x0018: 'P-384', 0x0019: 'P-521', 0x001d: 'X25519', 0x001e: 'X448',
  0x0100: 'ffdhe2048', 0x0101: 'ffdhe3072', 0x0102: 'ffdhe4096', 0x0103: 'ffdhe6144', 0x0104: 'ffdhe8192',
  0x11eb: 'SecP256r1MLKEM768', 0x11ec: 'X25519MLKEM768', 0x11ed: 'SecP384r1MLKEM1024', 0x11ee: 'curveSM2MLKEM768',
  0x6399: 'X25519Kyber768Draft00', 0x639a: 'SecP256r1Kyber768Draft00', 0x0200: 'MLKEM512', 0x0201: 'MLKEM768', 0x0202: 'MLKEM1024',
};
const PQ = new Set([0x11eb, 0x11ec, 0x11ed, 0x11ee, 0x6399, 0x639a, 0x0200, 0x0201, 0x0202]);
const MLDSA = { 0x0904: 'ML-DSA-44', 0x0905: 'ML-DSA-65', 0x0906: 'ML-DSA-87' };
const VERS = { 0x0300: 'SSL3', 0x0301: '1.0', 0x0302: '1.1', 0x0303: '1.2', 0x0304: '1.3' };
const SUITES = { 0x1301: 'TLS_AES_128_GCM_SHA256', 0x1302: 'TLS_AES_256_GCM_SHA384', 0x1303: 'TLS_CHACHA20_POLY1305_SHA256' };
const HRR = Buffer.from('cf21ad74e59a6111be1d8c021e65b891c2a211167abb8c5e079e09e2c8a8339c', 'hex');
const grease = v => (v & 0x0f0f) === 0x0a0a && (v >> 8) === (v & 0xff);
const hex4 = v => '0x' + v.toString(16).padStart(4, '0');
const gname = g => GROUPS[g] || hex4(g);
const vname = v => VERS[v] || hex4(v);
const MODES = { 'pq-first': 'X25519MLKEM768:X25519:P-256:P-384', classical: 'X25519:P-256:P-384', 'pq-only': 'X25519MLKEM768' };

// ------------------------------------------------------------------------------------------------ parsing
class Reader {
  constructor(b) { this.b = b; this.o = 0; }
  left() { return this.b.length - this.o; }
  need(n) { if (this.o + n > this.b.length) throw new Error('short field at byte ' + this.o); }
  u8() { this.need(1); return this.b[this.o++]; }
  u16() { this.need(2); const v = this.b.readUInt16BE(this.o); this.o += 2; return v; }
  bytes(n) { this.need(n); const v = this.b.subarray(this.o, this.o + n); this.o += n; return v; }
  vec8() { return this.bytes(this.u8()); }
  vec16() { return this.bytes(this.u16()); }
}
const u16s = b => { const a = []; for (let i = 0; i + 1 < b.length; i += 2) a.push(b.readUInt16BE(i)); return a; };

// The first ClientHello at the start of a connection: null while more bytes are needed.
function firstHello(buf) {
  if (!buf.length) return null;
  if (buf[0] !== 0x16) return { ok: false, reason: /[A-Z]/.test(String.fromCharCode(buf[0])) ? 'plain HTTP, not TLS' : 'not TLS' };
  const parts = []; let off = 0, records = 0;
  while (off + 5 <= buf.length) {
    if (buf[off] !== 0x16) return { ok: false, reason: 'record type ' + buf[off] + ' before the hello ended' };
    const len = buf.readUInt16BE(off + 3);
    if (off + 5 + len > buf.length) return null;
    parts.push(buf.subarray(off + 5, off + 5 + len)); records++; off += 5 + len;
    const hs = Buffer.concat(parts);
    if (hs.length >= 4) {
      if (hs[0] !== 0x01) return { ok: false, reason: 'first handshake message is not a ClientHello' };
      const size = 4 + hs.readUIntBE(1, 3);
      if (hs.length >= size) return { ok: true, msg: hs.subarray(0, size), records, wire: off };
    }
  }
  return null;
}

// The plaintext handshake messages at the start of one direction of a connection. Handshake records are joined and
// cut into messages, change-cipher-spec records are skipped, and anything else (encrypted data, alerts) ends it.
function plainMessages(buf, stopAfter) {
  const out = []; let hs = Buffer.alloc(0), off = 0;
  while (off + 5 <= buf.length) {
    const type = buf[off], len = buf.readUInt16BE(off + 3);
    if (off + 5 + len > buf.length) break;
    const frag = buf.subarray(off + 5, off + 5 + len); off += 5 + len;
    if (type === 0x14) continue;
    if (type !== 0x16) break;
    hs = Buffer.concat([hs, frag]);
    while (hs.length >= 4 && hs.length >= 4 + hs.readUIntBE(1, 3)) {
      const n = hs.readUIntBE(1, 3), m = { type: hs[0], body: hs.subarray(4, 4 + n) };
      out.push(m); hs = hs.subarray(4 + n);
      if (stopAfter(m)) return out;
    }
  }
  return out;
}

function parseClientHello(body) {
  const r = new Reader(body), o = {
    legacy_version: 0, ciphers: [], exts: [], groups: [], shares: [], sigalgs: [], alpn: [], versions: [],
    sni: '', ech: false, psk: false, early_data: false, grease: false,
  };
  o.legacy_version = r.u16(); r.bytes(32); r.vec8();
  o.ciphers = u16s(r.vec16()); r.vec8();
  if (r.left() < 2) return o;
  const e = new Reader(r.vec16());
  while (e.left() >= 4) {
    const t = e.u16(), d = e.vec16(), x = new Reader(d);
    o.exts.push(t);
    if (grease(t)) { o.grease = true; continue; }
    if (t === 0x0000) { const y = new Reader(x.vec16()); while (y.left() >= 3) { const nt = y.u8(), nm = y.vec16(); if (nt === 0) o.sni = nm.toString('latin1'); } }
    else if (t === 0x000a) o.groups = u16s(x.vec16());
    else if (t === 0x000d) o.sigalgs = u16s(x.vec16());
    else if (t === 0x0010) { const y = new Reader(x.vec16()); while (y.left() >= 1) o.alpn.push(y.vec8().toString('latin1')); }
    else if (t === 0x002b) o.versions = u16s(x.vec8());
    else if (t === 0x0033) { const y = new Reader(x.vec16()); while (y.left() >= 4) { const g = y.u16(), k = y.vec16(); o.shares.push({ group: g, bytes: k.length }); } }
    else if (t === 0xfe0d) o.ech = true;
    else if (t === 0x0029) o.psk = true;
    else if (t === 0x002a) o.early_data = true;
  }
  if (o.groups.some(grease) || o.versions.some(grease) || o.ciphers.some(grease)) o.grease = true;
  return o;
}

function parseServerHello(body) {
  const r = new Reader(body);
  const o = { version: r.u16(), hrr: r.bytes(32).equals(HRR), group: null };
  r.vec8(); o.cipher = r.u16(); r.u8();
  if (r.left() >= 2) {
    const e = new Reader(r.vec16());
    while (e.left() >= 4) {
      const t = e.u16(), d = e.vec16();
      if (t === 0x002b && d.length >= 2) o.version = d.readUInt16BE(0);
      if (t === 0x0033 && d.length >= 2) o.group = d.readUInt16BE(0);
    }
  }
  return o;
}

// Everything one connection showed, from the bytes each side sent in the clear.
function analyse(rec) {
  const a = { hello_parsed: 'no' };
  if (!rec.first || !rec.first.ok) return a;
  a.client_hello_bytes = rec.first.msg.length; a.first_flight_bytes = rec.first.wire; a.records = rec.first.records;
  a.hello_hex = rec.first.msg.toString('hex');
  try { a.ch = parseClientHello(rec.first.msg.subarray(4)); a.hello_parsed = 'yes'; } catch (e) { a.hello_parsed = 'error: ' + e.message; return a; }
  const hellos = plainMessages(Buffer.concat(rec.c2s), m => m.type !== 0x01).filter(m => m.type === 0x01);
  if (hellos.length > 1) {
    a.hello2_hex = hellos[1].body.toString('hex');
    try { a.ch2 = parseClientHello(hellos[1].body); } catch (e) { a.ch2 = null; }
  }
  for (const m of plainMessages(Buffer.concat(rec.s2c), m => m.type === 0x0e)) {
    if (m.type === 0x02) {
      try {
        const sh = parseServerHello(m.body);
        if (sh.hrr) a.hrr = sh.group;
        else { a.version = sh.version; a.group = sh.group; a.cipher = sh.cipher; }
      } catch (e) { /* a reply we cannot read is left blank */ }
    } else if (m.type === 0x0c && m.body.length >= 3 && m.body[0] === 3) a.group = m.body.readUInt16BE(1);
  }
  return a;
}

function why(err) {
  const c = String(err && err.code || ''), m = String(err && err.message || '');
  const al = /ALERT_([A-Z_]+)$/.exec(c);
  if (al) return 'client refused our certificate or settings (alert ' + al[1].toLowerCase() + ')';
  if (/NO_SUITABLE_KEY_SHARE|NO_SHARED_GROUP|NO_SHARED_CIPHER|NO_PROTOCOLS_AVAILABLE|UNSUPPORTED_PROTOCOL/.test(c)) return 'no common settings (' + c.replace(/^ERR_SSL_/, '').toLowerCase() + ')';
  if (c === 'ECONNRESET' || /hang up|disconnected/i.test(m)) return 'client closed the connection during the handshake';
  if (/timeout/i.test(m)) return 'handshake timed out';
  return 'handshake failed (' + (c || m).slice(0, 80) + ')';
}

// ------------------------------------------------------------------------------------------------ output
fs.mkdirSync(OUT, { recursive: true });
const CSV = path.join(OUT, 'hellos.csv'), JSONL = path.join(OUT, 'hellos.jsonl');
const COLS = ['conn', 'time_utc', 'port', 'device', 'app', 'server_mode', 'remote', 'hello_parsed', 'client_hello_bytes',
  'first_flight_bytes', 'records', 'tls_versions_offered', 'pq_groups_offered', 'pq_key_share_sent', 'pq_key_share_bytes',
  'groups_offered', 'key_shares_sent', 'mldsa_sigalgs_offered', 'sigalgs_count', 'cipher_suites_count', 'extensions_count',
  'grease', 'alpn', 'sni', 'ech_ext', 'psk', 'hrr_group', 'second_hello_key_shares', 'negotiated_version', 'negotiated_group',
  'negotiated_cipher', 'result', 'user_agent'];
if (!fs.existsSync(CSV)) fs.writeFileSync(CSV, COLS.join(',') + '\n');
const q = v => { const s = v === undefined || v === null ? '' : String(v); return /[",\n]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s; };
const nf = n => Number(n).toLocaleString('en-US');

function row(rec, a, m) {
  const ch = a.ch || {};
  const groups = (ch.groups || []).filter(g => !grease(g));
  const shares = (ch.shares || []).filter(s => !grease(s.group));
  const pqShares = shares.filter(s => PQ.has(s.group));
  return {
    conn: rec.id, time_utc: rec.t, port: rec.port, device: m.device || '', app: m.app || '', server_mode: m.server || 'pq-first',
    remote: rec.remote, hello_parsed: a.hello_parsed, client_hello_bytes: a.client_hello_bytes ?? '', first_flight_bytes: a.first_flight_bytes ?? '',
    records: a.records ?? '',
    tls_versions_offered: (ch.versions && ch.versions.length ? ch.versions : ch.legacy_version ? [ch.legacy_version] : []).filter(v => !grease(v)).map(vname).join(' '),
    pq_groups_offered: groups.filter(g => PQ.has(g)).map(gname).join(' ') || (a.ch ? 'none' : ''),
    pq_key_share_sent: pqShares.map(s => gname(s.group)).join(' ') || (a.ch ? 'none' : ''),
    pq_key_share_bytes: pqShares.reduce((t, s) => t + s.bytes, 0) || (a.ch ? 0 : ''),
    groups_offered: groups.map(gname).join(' '),
    key_shares_sent: shares.map(s => gname(s.group) + ':' + s.bytes).join(' '),
    mldsa_sigalgs_offered: (ch.sigalgs || []).filter(s => MLDSA[s]).map(s => MLDSA[s]).join(' ') || (a.ch ? 'none' : ''),
    sigalgs_count: (ch.sigalgs || []).filter(s => !grease(s)).length || '',
    cipher_suites_count: (ch.ciphers || []).filter(s => !grease(s)).length || '',
    extensions_count: (ch.exts || []).filter(t => !grease(t)).length || '',
    grease: a.ch ? (ch.grease ? 'yes' : 'no') : '', alpn: (ch.alpn || []).join(' '), sni: ch.sni || '',
    ech_ext: a.ch ? (ch.ech ? 'yes' : 'no') : '', psk: a.ch ? (ch.psk ? 'yes' : 'no') : '',
    hrr_group: a.hrr ? gname(a.hrr) : '',
    second_hello_key_shares: a.ch2 ? a.ch2.shares.filter(s => !grease(s.group)).map(s => gname(s.group) + ':' + s.bytes).join(' ') : '',
    negotiated_version: a.version ? vname(a.version) : '', negotiated_group: a.group ? gname(a.group) : '',
    negotiated_cipher: a.cipher ? (SUITES[a.cipher] || hex4(a.cipher)) : '',
    result: rec.result || rec.tlsErr || rec.sockErr || 'closed', user_agent: rec.ua || '',
  };
}

function finish(rec) {
  if (rec.done) return; rec.done = true;
  const m = MAP_BY_PORT[rec.port] || {};
  const a = analyse(rec), r = row(rec, a, m);
  fs.appendFileSync(CSV, COLS.map(k => q(r[k])).join(',') + '\n');
  fs.appendFileSync(JSONL, JSON.stringify({ ...r, ch: a.ch, ch2: a.ch2, hello_hex: a.hello_hex, hello2_hex: a.hello2_hex, request: rec.request || '' }) + '\n');
  const pq = r.pq_key_share_sent && r.pq_key_share_sent !== 'none' ? `sent ${r.pq_key_share_sent} (${nf(r.pq_key_share_bytes)} B)`
    : r.pq_groups_offered && r.pq_groups_offered !== 'none' ? `offered ${r.pq_groups_offered}, no key share` : 'none';
  console.log(`#${r.conn} ${r.port} ${[m.device, m.app].filter(Boolean).join(' ') || '?'} | ` +
    (a.ch ? `hello ${nf(r.client_hello_bytes)} B | PQ ${pq} | ${r.hrr_group ? 'retry asked for ' + r.hrr_group + ' | ' : ''}agreed ${r.negotiated_group || '-'} | ` : '') + r.result);
}

// ------------------------------------------------------------------------------------------------ the server side
// The client's bytes reach TLS through this tap, which also keeps a copy of both directions (up to 64 KB each).
class Tap extends Duplex {
  constructor(raw, first, rec) {
    super({ allowHalfOpen: true });
    this.raw = raw; this.rec = rec;
    rec.keep('c2s', first); this.push(first);
    raw.on('data', d => { rec.keep('c2s', d); if (!this.push(d)) raw.pause(); });
    raw.on('end', () => this.push(null));
    raw.on('close', () => this.destroy());
  }
  _read() { this.raw.resume(); }
  _write(chunk, enc, cb) { this.rec.keep('s2c', chunk); if (this.raw.destroyed) return cb(); this.raw.write(chunk, () => cb()); }
  _final(cb) { this.raw.end(); cb(); }
  _destroy(err, cb) { this.raw.destroy(); cb(err); }
}

let KEYPEM, CERTPEM;
try { KEYPEM = fs.readFileSync(KEY); CERTPEM = fs.readFileSync(CERT); }
catch (e) { console.error('Missing certificate or key (' + e.message + '). Make them first, see README.md.'); process.exit(1); }
const PQ_OK = (() => { try { tls.createSecureContext({ key: KEYPEM, cert: CERTPEM, ecdhCurve: MODES['pq-only'] }); return true; } catch { return false; } })();
const curvesFor = mode => (PQ_OK ? MODES[mode] : MODES.classical) || MODES['pq-first'];

function page(rec, a, m) {
  const r = row(rec, a, m);
  const body = ['CysecIn Lab 9: the first message your app sent', '',
    `Port ${rec.port}${m.app ? ' (' + [m.device, m.app].filter(Boolean).join(', ') + ')' : ''}`,
    `First message: ${nf(r.client_hello_bytes)} bytes`,
    `Post-quantum key exchange offered: ${r.pq_groups_offered}`,
    `Post-quantum key share sent: ${r.pq_key_share_sent}${r.pq_key_share_bytes ? ' (' + nf(r.pq_key_share_bytes) + ' bytes)' : ''}`,
    `Key exchange agreed: ${r.negotiated_group || 'unknown'}`, '',
    'Lab 9 keeps only this first message and the name your app gives itself. You can close this page.', ''].join('\n');
  return 'HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\nConnection: close\r\n' +
    `Content-Length: ${Buffer.byteLength(body)}\r\n\r\n` + body;
}

let seq = 0;
function onConn(raw, port) {
  const rec = {
    id: ++seq, t: new Date().toISOString(), port, remote: (raw.remoteAddress || '').replace(/^::ffff:/, ''),
    c2s: [], c2sLen: 0, s2c: [], s2cLen: 0, result: '', done: false,
    keep(dir, d) { if (this[dir + 'Len'] < 65536) { this[dir].push(d); this[dir + 'Len'] += d.length; } },
  };
  const m = MAP_BY_PORT[port] || {};
  raw.setNoDelay(true);
  raw.setTimeout(20000, () => { rec.result ||= 'no reply for 20 s'; raw.destroy(); });
  raw.on('error', e => { rec.sockErr ||= 'socket error ' + (e.code || e.message); });
  raw.on('close', () => finish(rec));
  let buf = Buffer.alloc(0);
  raw.on('data', function first(chunk) {
    buf = Buffer.concat([buf, chunk]);
    const fh = firstHello(buf);
    if (!fh && buf.length < 65536) return;
    raw.removeListener('data', first); raw.pause();
    rec.first = fh || { ok: false, reason: 'hello over 64 KB' };
    if (!rec.first.ok) {
      rec.result = rec.first.reason; rec.keep('c2s', buf);
      if (/plain HTTP/.test(rec.result)) raw.end('HTTP/1.1 400 Bad Request\r\nContent-Type: text/plain\r\nConnection: close\r\n\r\nThis lab port speaks HTTPS only.\n');
      else raw.destroy();
      return;
    }
    const srv = tls.createServer({ key: KEYPEM, cert: CERTPEM, ecdhCurve: curvesFor(m.server || 'pq-first'),
      ALPNProtocols: ['http/1.1'], handshakeTimeout: 15000 });
    srv.on('tlsClientError', err => { rec.tlsErr ||= why(err); });
    srv.on('secureConnection', ts => {
      rec.result = 'handshake done';
      ts.on('error', () => {});
      let req = Buffer.alloc(0);
      ts.on('data', d => {
        req = Buffer.concat([req, d]);
        const end = req.indexOf('\r\n\r\n');
        if (end < 0 && req.length < 16384) return;
        const head = req.subarray(0, end < 0 ? req.length : end).toString('latin1');
        const ua = /^user-agent:[ \t]*(.*)$/im.exec(head);
        rec.ua = ua ? ua[1].trim().slice(0, 300) : ''; rec.request = head.split('\r\n')[0].slice(0, 200);
        rec.result = 'handshake done, request read';
        ts.end(page(rec, analyse(rec), m));
        ts.removeAllListeners('data');
      });
    });
    srv.emit('connection', new Tap(raw, buf, rec));
  });
}

// ------------------------------------------------------------------------------------------------ start
function readMap(file) {
  if (!fs.existsSync(file)) return [];
  const lines = fs.readFileSync(file, 'utf8').split(/\r?\n/).filter(l => l.trim() && !l.trim().startsWith('#'));
  const head = lines.shift().split(',').map(s => s.trim());
  return lines.map(l => { const c = l.split(','); return Object.fromEntries(head.map((h, i) => [h, (c[i] || '').trim()])); })
    .filter(r => /^\d+$/.test(r.port));
}
const MAP_ROWS = readMap(MAP);
const MAP_BY_PORT = Object.fromEntries(MAP_ROWS.map(r => [Number(r.port), r]));
const PORTS = MAP_ROWS.length ? MAP_ROWS.map(r => Number(r.port)) : Array.from({ length: 30 }, (_, i) => 9441 + i);
console.log(`Lab 9 listener, Node ${process.version}, OpenSSL ${process.versions.openssl}; server ` +
  (PQ_OK ? 'can agree on X25519MLKEM768' : 'has NO post-quantum key exchange (Node too old), so every port runs classical'));
console.log(`Writing ${CSV} and ${JSONL}`);
let up = 0;
for (const port of PORTS) {
  const s = net.createServer(raw => onConn(raw, port));
  s.on('error', e => console.log(`port ${port}: ${e.code || e.message}`));
  s.listen(port, HOST, () => { if (++up === PORTS.length) console.log(`Listening on ${HOST}, ports ${PORTS[0]}-${PORTS[PORTS.length - 1]} (${up} ports)`); });
}
process.on('SIGINT', () => { console.log(`\nStopped after ${seq} connections.`); process.exit(0); });
process.on('SIGTERM', () => process.exit(0));
