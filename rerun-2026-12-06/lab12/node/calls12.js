// Lab 12: WebRTC calls between browsers, and from a browser to a pion (Go) media server.
// Each call carries an audio track (a generated tone, so no microphone is needed) and a data channel.
// We time the call from the offerer applying the answer until the data channel opens, and read each side's
// transport stats. The DTLS handshake itself is in the packet capture.
// Usage (inside the Playwright 1.65.2 container):
//   PAIRS=chromium>firefox,firefox>pion TRIALS=3 LABEL=A node calls12.js
// "a>b": a makes the offer, b answers. In WebRTC the answerer is the DTLS client by default.
// "x>pion" sends the browser's offer to the pion answerer on 127.0.0.1:8080; "x>pion-server" makes pion the DTLS server.
// Re-run 6 Dec 2026: TURN=<url> (with TURN_USER, TURN_PASS) sends both ends through that TURN server only
// (iceTransportPolicy "relay"), e.g. TURN='turns:172.29.12.20:5349?transport=tcp' for TURN over TLS.
const pw = require('playwright-core');
const fs = require('fs');

const LABEL = process.env.LABEL || 'run';
const TRIALS = +(process.env.TRIALS || 3);
const PAIRS = (process.env.PAIRS || 'chromium>chromium').split(',').map(p => p.split('>'));
const FFPQ = process.env.FFPQ || 'default'; // 'off' sets media.webrtc.enable_pq_hybrid_kex=false in Firefox
const FFSHARE = process.env.FFSHARE || 'default'; // 'on' sets media.webrtc.send_mlkem_keyshare=true in Firefox
const OUT = `/lab/logs/${LABEL}.jsonl`;
const TURN = process.env.TURN || '';
const HOLD = +(process.env.HOLD || 0);   // seconds of audio after the call connects, then each side's receive stats
const CFG = TURN ? { iceServers: [{ urls: TURN, username: process.env.TURN_USER, credential: process.env.TURN_PASS }],
  iceTransportPolicy: 'relay' } : { iceServers: [] };

const opts = {
  chromium: { args: ['--disable-features=WebRtcHideLocalIpsWithMdns', '--autoplay-policy=no-user-gesture-required',
    ...(process.env.CHROMIUM_ARGS ? process.env.CHROMIUM_ARGS.split(' ') : [])] },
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
// Returns { p: page, ver: browser version, close() }.
// With a TURN server set, each Firefox end runs in its own persistent profile: Firefox applies Playwright's
// ignoreHTTPSErrors to WebRTC's TURN-over-TLS connection only in its default profile, and without it Firefox
// refuses the lab certificate (it sends an alert right after the server's certificate). Chromium gets
// --ignore-certificate-errors through CHROMIUM_ARGS instead. Neither changes the TLS handshake itself.
async function page(kind) {
  if (TURN && kind === 'firefox') {
    const ctx = await pw.firefox.launchPersistentContext(fs.mkdtempSync('/tmp/ff-'), { ...opts.firefox, ignoreHTTPSErrors: true });
    const p = ctx.pages()[0] || await ctx.newPage();
    await p.goto('about:blank');
    const ver = await p.evaluate(() => (navigator.userAgent.match(/Firefox\/([\d.]+)/) || [])[1]);
    return { p, ver, close: () => ctx.close() };
  }
  if (!browsers[kind]) browsers[kind] = await pw[kind].launch(opts[kind]);
  const ctx = await browsers[kind].newContext({ ignoreHTTPSErrors: !!TURN });
  const p = await ctx.newPage();
  await p.goto('about:blank');
  return { p, ver: browsers[kind].version(), close: () => ctx.close() };
}

const setup = `
window.mk = (offerer, cfg) => {
  window.pc = new RTCPeerConnection(cfg);
  window.ev = {};
  pc.onconnectionstatechange = () => { ev[pc.connectionState] = performance.now(); };
  const opened = (ch) => new Promise(r => { ch.onopen = () => { ev.dcopen = performance.now(); r(); }; });
  if (offerer) { window.dcp = opened(pc.createDataChannel('x')); }
  else { window.dcp = new Promise(r => { pc.ondatachannel = e => opened(e.channel).then(r); }); }
  const ac = new AudioContext(); const osc = ac.createOscillator(); const dst = ac.createMediaStreamDestination();
  osc.connect(dst); osc.start(); dst.stream.getTracks().forEach(t => pc.addTrack(t, dst.stream));
  // the far end's audio plays into an audio element: without one the browser never takes audio out of its jitter buffer
  pc.ontrack = (e) => { const a = new Audio(); a.srcObject = e.streams[0] || new MediaStream([e.track]); window.ra = a;
    a.play().catch(err => { window.raErr = String(err); }); };
  // a second data channel for timing (HOLD runs): unordered and never resent, like audio packets, opened on both ends by id
  window.pch = pc.createDataChannel('probe', { negotiated: true, id: 9, ordered: false, maxRetransmits: 0 });
  window.rx = [];
  pch.onmessage = (e) => { const t = Date.now(); const m = e.data.split(' '); rx.push([+m[0], t - +m[1]]); };
};
// sends a numbered, time-stamped message every 20 ms for ms milliseconds (both ends at once), then waits 3 s for late ones.
// Both browsers run on the same machine, so the receiver's clock minus the stamp is the one-way delay.
window.probe = (ms) => new Promise(res => {
  let seq = 0; const pad = ' ' + 'x'.repeat(120);
  const iv = setInterval(() => { if (pch.readyState === 'open') pch.send(seq++ + ' ' + Date.now() + pad); }, 20);
  setTimeout(() => { clearInterval(iv); setTimeout(() => res(seq), 3000); }, ms);
});
window.gathered = () => new Promise(r => {
  if (pc.iceGatheringState === 'complete') return r();
  pc.onicegatheringstatechange = () => { if (pc.iceGatheringState === 'complete') r(); };
  setTimeout(r, 8000);
});
window.stats = async () => {
  const out = {};
  (await pc.getStats()).forEach(s => {
    if (s.type === 'transport') out.transport = { dtlsState: s.dtlsState, tlsVersion: s.tlsVersion, dtlsCipher: s.dtlsCipher,
      srtpCipher: s.srtpCipher, dtlsRole: s.dtlsRole, iceRole: s.iceRole, tlsGroup: s.tlsGroup, packetsSent: s.packetsSent };
    if (s.type === 'certificate') (out.certs = out.certs || []).push(s.fingerprintAlgorithm);
    if (s.type === 'candidate-pair' && s.nominated && s.state === 'succeeded') out.pairLocal = s.localCandidateId;
    if (s.type === 'local-candidate') (out.local = out.local || {})[s.id] = { type: s.candidateType, protocol: s.protocol,
      relayProtocol: s.relayProtocol, url: s.url };
    if (s.type === 'candidate-pair' && s.nominated && s.state === 'succeeded') out.pairRtt = { current: s.currentRoundTripTime,
      total: s.totalRoundTripTime, responses: s.responsesReceived };
    if (s.type === 'inbound-rtp' && s.kind === 'audio') out.audioIn = { packetsReceived: s.packetsReceived, packetsLost: s.packetsLost,
      jitter: s.jitter, jitterBufferDelay: s.jitterBufferDelay, jitterBufferEmittedCount: s.jitterBufferEmittedCount,
      concealedSamples: s.concealedSamples, totalSamplesReceived: s.totalSamplesReceived };
  });
  if (out.pairLocal && out.local) out.selectedLocal = out.local[out.pairLocal];
  delete out.local;
  return out;
};
`;

async function call(a, b, trial) {
  const rec = { label: LABEL, offerer: a, answerer: b, trial, ffpq: FFPQ, ffshare: FFSHARE, turn: TURN, ts: new Date().toISOString() };
  const A = await page(a), pa = A.p;
  rec.offererVersion = A.ver;
  await pa.evaluate(setup);
  await pa.evaluate((cfg) => mk(true, cfg), CFG);
  const offer = await pa.evaluate(async () => { await pc.setLocalDescription(await pc.createOffer()); await gathered(); return pc.localDescription.sdp; });
  let answer, pb = null, B = null;
  if (b.startsWith('pion')) {
    const role = b === 'pion-server' ? 'server' : 'client';
    const res = await fetch(`http://127.0.0.1:8080/offer?role=${role}`, { method: 'POST', body: offer });
    answer = await res.text();
    rec.answererVersion = 'pion/webrtc v4 (see pion/go.mod)';
  } else {
    B = await page(b); pb = B.p;
    rec.answererVersion = B.ver;
    await pb.evaluate(setup);
    await pb.evaluate((cfg) => mk(false, cfg), CFG);
    answer = await pb.evaluate(async (o) => {
      await pc.setRemoteDescription({ type: 'offer', sdp: o });
      await pc.setLocalDescription(await pc.createAnswer()); await gathered(); return pc.localDescription.sdp;
    }, offer);
  }
  rec.answerSetup = (answer.match(/a=setup:(\w+)/) || [])[1];
  // candidates each side put in its SDP (relay-only runs should show only "relay")
  const cands = (sdp) => (sdp.match(/a=candidate:[^\r\n]*/g) || []).map(c => (c.match(/ typ (\w+)/) || [])[1]);
  rec.offerCands = cands(offer); rec.answerCands = cands(answer);
  const t = await pa.evaluate(async (ans) => {
    const t0 = performance.now();
    await pc.setRemoteDescription({ type: 'answer', sdp: ans });
    const ok = await Promise.race([dcp.then(() => true), new Promise(r => setTimeout(() => r(false), 20000))]);
    return { ok, connected_ms: ev.connected ? Math.round(ev.connected - t0) : null, dcopen_ms: ev.dcopen ? Math.round(ev.dcopen - t0) : null,
      state: pc.connectionState };
  }, answer);
  Object.assign(rec, t);
  if (HOLD && rec.ok) {
    rec.hold_s = HOLD;
    if (pb) {
      const [sa, sb] = await Promise.all([pa.evaluate(ms => probe(ms), HOLD * 1000), pb.evaluate(ms => probe(ms), HOLD * 1000)]);
      const got = () => ({ rx, playing: !!window.ra && !window.ra.paused, err: window.raErr || null, vis: document.visibilityState });
      const [ga, gb] = [await pa.evaluate(got), await pb.evaluate(got)];
      // offererRx: what the offerer received from the answerer (sent: answererSent), and the other way round
      rec.probe = { offererSent: sa, answererSent: sb, offererRx: ga.rx, answererRx: gb.rx };
      rec.audioOut = { offerer: { playing: ga.playing, err: ga.err, vis: ga.vis }, answerer: { playing: gb.playing, err: gb.err, vis: gb.vis } };
    } else await new Promise(r => setTimeout(r, HOLD * 1000));
  }
  rec.offererStats = await pa.evaluate(() => stats());
  if (pb) rec.answererStats = await pb.evaluate(() => stats());
  await A.close();
  if (B) await B.close();
  fs.appendFileSync(OUT, JSON.stringify(rec) + '\n');
  console.log(`${a} > ${b} #${trial}: ${rec.ok ? 'connected' : 'FAILED'} ${rec.dcopen_ms ?? '-'} ms, ` +
    `DTLS ${rec.offererStats?.transport?.tlsVersion ?? '?'} ${rec.offererStats?.transport?.dtlsCipher ?? ''} srtp ${rec.offererStats?.transport?.srtpCipher ?? ''} group ${rec.offererStats?.transport?.tlsGroup ?? '?'}` +
    ` via ${JSON.stringify(rec.offererStats?.selectedLocal ?? null)}`);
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
