// Nep-Toon, nep-weerdienst en nep-bezorgdienst voor test/vier.test.sh. De toestand staat in toon.json, zodat de test hem kan zetten en lezen.
// Gebruik: node toonvier.js <map> <poort>
'use strict';
const http = require('http'), fs = require('fs'), path = require('path'), crypto = require('crypto'), W = process.argv[2], F = path.join(W, 'toon.json');
const rd = () => JSON.parse(fs.readFileSync(F, 'utf8')), wr = o => fs.writeFileSync(F, JSON.stringify(o)), log = (f, t) => fs.appendFileSync(path.join(W, f), t + '\n');
http.createServer((q, r) => {
  const u = new URL(q.url, 'http://x'), p = u.searchParams, a = p.get('action'), send = (c, b) => { r.writeHead(c, { 'Content-Type': 'application/json' }); r.end(typeof b === 'string' ? b : JSON.stringify(b)); }, ok = { result: 'ok' };
  if (u.pathname.startsWith('/push/')) {       // bezorgdienst: ontsleutelt zoals een telefoon
    const B = []; q.on('data', d => B.push(d)).on('end', () => { const n = u.pathname.slice(6), T = rd().telefoon[n], b = Buffer.concat(B); if (!T) return send(410, ''); if (T.stuk) return send(500, '');
      const ec = crypto.createECDH('prime256v1'); ec.setPrivateKey(T.priv, 'base64url'); const as = b.subarray(21, 86), hk = (s, k, i, l) => Buffer.from(crypto.hkdfSync('sha256', k, s, i, l)), ikm = hk(Buffer.from(T.auth, 'base64url'), ec.computeSecret(as), Buffer.concat([Buffer.from('WebPush: info\0'), ec.getPublicKey(), as]), 32);
      const d = crypto.createDecipheriv('aes-128-gcm', hk(b.subarray(0, 16), ikm, 'Content-Encoding: aes128gcm\0', 16), hk(b.subarray(0, 16), ikm, 'Content-Encoding: nonce\0', 12)); d.setAuthTag(b.subarray(-16));
      const t = Buffer.concat([d.update(b.subarray(86, -16)), d.final()]).subarray(0, -1).toString(), j = JSON.parse(t); log('push.log', `${n}|${j.k}|${j.p}|${q.headers.urgency}|${j.t}|${j.b}`); send(201, ''); }); return; }
  const S = rd(); if (S.stil) return send(500, '');
  if (u.pathname === '/meteo') return S.weer && p.get('daily') ? send(200, { daily: { time: S.weer.map(x => x[0]), temperature_2m_mean: S.weer.map(x => x[1]) } }) : send(500, '');
  if (u.pathname === '/hcb_config') return send(200, { states: [{ state: [{ id: ['0'], tempValue: ['2100'] }, { id: ['1'], tempValue: [String(S.thuis || 2000)] }] }] });
  if (u.pathname === '/hcb_rrd') { const l = p.get('loggerName'), f = +p.get('from'), t = +(p.get('to') || 1e11), o = {}; if (!S.meter || !S.meter[l]) return send(200, { result: 'error', error: 'unknown logger' }); for (const [k, v] of S.meter[l]) if (k >= f && k <= t) o[k] = v; return send(200, o); }
  if (u.pathname === '/happ_thermstat') {
    if (a === 'getThermostatInfo') { const o = { ...ok }; for (const k of ['currentTemp', 'currentSetpoint', 'programState', 'activeState', 'nextTime', 'nextSetpoint']) o[k] = String(S[k] ?? 0); return send(200, o); }
    if (a === 'GetHolidays') return send(200, { ...ok, entry: S.vakantie ? [S.vakantie] : [] });
    if (S.weiger) return send(200, { result: 'error' });
    if (a === 'changeSchemeState') { S.programState = +p.get('state'); S.activeState = +p.get('temperatureState'); S.currentSetpoint = [2100, S.thuis || 2000, 1600, 1500][S.activeState]; wr(S); log('zet.log', `stand ${S.programState} ${S.activeState}`); return send(200, ok); }
    if (a === 'RemoveHoliday') { if (!S.vakantie || S.vakantie.entryId !== p.get('entryId')) return send(200, { result: 'error' }); S.vakantie = null; wr(S); log('zet.log', 'vakantie weg'); return send(200, ok); } }
  send(404, '');
}).listen(+process.argv[3], '127.0.0.1');
