// Lab 12: WebRTC calls between browsers, and from a browser to a pion (Go) media server.
// Each call carries an audio track (a generated tone, so no microphone is needed) and a data channel.
// We time the call from the offerer applying the answer until the data channel opens, and read each side's
// transport stats. The DTLS handshake itself is in the packet capture.
// Usage (inside the Playwright 1.65.2 container):
//   PAIRS=chromium>firefox,firefox>pion TRIALS=3 LABEL=A node calls12.js
// "a>b": a makes the offer, b answers. In WebRTC the answerer is the DTLS client by default.
// "x>pion" sends the browser's offer to the pion answerer on 127.0.0.1:8080; "x>pion-server" makes pion the DTLS server.
const pw = require('playwright-core');
const fs = require('fs');

const LABEL = process.env.LABEL || 'run';
const TRIALS = +(process.env.TRIALS || 3);
const PAIRS = (process.env.PAIRS || 'chromium>chromium').split(',').map(p => p.split('>'));
const FFPQ = process.env.FFPQ || 'default'; // 'off' sets media.webrtc.enable_pq_hybrid_kex=false in Firefox
const FFSHARE = process.env.FFSHARE || 'default'; // 'on' sets media.webrtc.send_mlkem_keyshare=true in Firefox
const OUT = `/lab/logs/${LABEL}.jsonl`;

const opts = {
  chromium: { args: ['--disable-features=WebRtcHideLocalIpsWithMdns', '--autoplay-policy=no-user-gesture-required'] },
  firefox: {
    firefoxUserPrefs: Object.assign({
      'media.peerconnection.ice.obfuscate_host_addresses': false,
      'media.autoplay.default': 0,
    }, FFPQ === 'off' ? { 'media.webrtc.enable_pq_hybrid_kex': false } : {},
    FFSHARE === 'on' ? { 'media.webrtc.send_mlkem_keyshare': true } : {}),
  },
  webkit: {},
};

const browsers = {};
async function page(kind) {
  if (!browsers[kind]) browsers[kind] = await pw[kind].launch(opts[kind]);
  const ctx = await browsers[kind].newContext();
  const p = await ctx.newPage();
  await p.goto('about:blank');
  return p;
}

const setup = `
window.mk = (offerer) => {
  window.pc = new RTCPeerConnection({ iceServers: [] });
  window.ev = {};
  pc.onconnectionstatechange = () => { ev[pc.connectionState] = performance.now(); };
  const opened = (ch) => new Promise(r => { ch.onopen = () => { ev.dcopen = performance.now(); r(); }; });
  if (offerer) { window.dcp = opened(pc.createDataChannel('x')); }
  else { window.dcp = new Promise(r => { pc.ondatachannel = e => opened(e.channel).then(r); }); }
  const ac = new AudioContext(); const osc = ac.createOscillator(); const dst = ac.createMediaStreamDestination();
  osc.connect(dst); osc.start(); dst.stream.getTracks().forEach(t => pc.addTrack(t, dst.stream));
};
window.gathered = () => new Promise(r => {
  if (pc.iceGatheringState === 'complete') return r();
  pc.onicegatheringstatechange = () => { if (pc.iceGatheringState === 'complete') r(); };
  setTimeout(r, 4000);
});
window.stats = async () => {
  const out = {};
  (await pc.getStats()).forEach(s => {
    if (s.type === 'transport') out.transport = { dtlsState: s.dtlsState, tlsVersion: s.tlsVersion, dtlsCipher: s.dtlsCipher,
      srtpCipher: s.srtpCipher, dtlsRole: s.dtlsRole, iceRole: s.iceRole, tlsGroup: s.tlsGroup, packetsSent: s.packetsSent };
    if (s.type === 'certificate') (out.certs = out.certs || []).push(s.fingerprintAlgorithm);
  });
  return out;
};
`;

async function call(a, b, trial) {
  const rec = { label: LABEL, offerer: a, answerer: b, trial, ffpq: FFPQ, ffshare: FFSHARE, ts: new Date().toISOString() };
  const pa = await page(a);
  rec.offererVersion = browsers[a].version();
  await pa.evaluate(setup);
  await pa.evaluate(() => mk(true));
  const offer = await pa.evaluate(async () => { await pc.setLocalDescription(await pc.createOffer()); await gathered(); return pc.localDescription.sdp; });
  let answer, pb = null;
  if (b.startsWith('pion')) {
    const role = b === 'pion-server' ? 'server' : 'client';
    const res = await fetch(`http://127.0.0.1:8080/offer?role=${role}`, { method: 'POST', body: offer });
    answer = await res.text();
    rec.answererVersion = 'pion/webrtc v4 (see pion/go.mod)';
  } else {
    pb = await page(b);
    rec.answererVersion = browsers[b].version();
    await pb.evaluate(setup);
    await pb.evaluate(() => mk(false));
    answer = await pb.evaluate(async (o) => {
      await pc.setRemoteDescription({ type: 'offer', sdp: o });
      await pc.setLocalDescription(await pc.createAnswer()); await gathered(); return pc.localDescription.sdp;
    }, offer);
  }
  rec.answerSetup = (answer.match(/a=setup:(\w+)/) || [])[1];
  const t = await pa.evaluate(async (ans) => {
    const t0 = performance.now();
    await pc.setRemoteDescription({ type: 'answer', sdp: ans });
    const ok = await Promise.race([dcp.then(() => true), new Promise(r => setTimeout(() => r(false), 20000))]);
    return { ok, connected_ms: ev.connected ? Math.round(ev.connected - t0) : null, dcopen_ms: ev.dcopen ? Math.round(ev.dcopen - t0) : null,
      state: pc.connectionState };
  }, answer);
  Object.assign(rec, t);
  rec.offererStats = await pa.evaluate(() => stats());
  if (pb) rec.answererStats = await pb.evaluate(() => stats());
  await pa.context().close();
  if (pb) await pb.context().close();
  fs.appendFileSync(OUT, JSON.stringify(rec) + '\n');
  console.log(`${a} > ${b} #${trial}: ${rec.ok ? 'connected' : 'FAILED'} ${rec.dcopen_ms ?? '-'} ms, ` +
    `DTLS ${rec.offererStats?.transport?.tlsVersion ?? '?'} ${rec.offererStats?.transport?.dtlsCipher ?? ''} srtp ${rec.offererStats?.transport?.srtpCipher ?? ''} group ${rec.offererStats?.transport?.tlsGroup ?? '?'}`);
}

(async () => {
  for (const [a, b] of PAIRS) {
    for (let i = 1; i <= TRIALS; i++) {
      try { await call(a, b, i); } catch (e) { console.log(`${a} > ${b} #${i}: ERROR ${String(e).slice(0, 200)}`);
        fs.appendFileSync(OUT, JSON.stringify({ label: LABEL, offerer: a, answerer: b, trial: i, error: String(e).slice(0, 500) }) + '\n'); }
    }
  }
  for (const b of Object.values(browsers)) await b.close();
})();
