#!/usr/bin/env node
// Controleert tpwa-hulp met een andere implementatie (Node/OpenSSL): kan een telefoon de melding echt lezen, en klopt de handtekening?
// Gebruik: node test/hulp.test.js <pad naar tpwa-hulp, of 'qemu-arm -L ... pad'>
'use strict';
const c = require('crypto'), { spawnSync } = require('child_process'), fs = require('fs'), os = require('os'), path = require('path');
const B = (process.argv[2] || '').split(' '); if (!B[0]) { console.log('geef het pad van tpwa-hulp'); process.exit(2); }
const W = fs.mkdtempSync(path.join(os.tmpdir(), 'hulp.')); let G = 0, F = 0;
const t = (n, a, b) => { if (a === b) { G++; console.log('  ✓  ' + n); } else { F++; console.log('  ✗  ' + n + '\n       kreeg: ' + a + ' | verwacht: ' + b); } };
const run = (a, inp) => spawnSync(B[0], [...B.slice(1), ...a], { input: inp, encoding: 'utf8' });
const u = b => Buffer.from(b).toString('base64url'), K = path.join(W, 'sleutel'), O = path.join(W, 'uit');
const hk = (salt, ikm, info, n) => Buffer.from(c.hkdfSync('sha256', ikm, salt, info, n));
function lees(buf, ec, auth) {          // RFC 8291, kant van de telefoon
  const salt = buf.subarray(0, 16), rs = buf.readUInt32BE(16), l = buf[20], as = buf.subarray(21, 21 + l), ct = buf.subarray(21 + l, -16), tag = buf.subarray(-16);
  const ikm = hk(auth, ec.computeSecret(as), Buffer.concat([Buffer.from('WebPush: info\0'), ec.getPublicKey(), as]), 32);
  const d = c.createDecipheriv('aes-128-gcm', hk(salt, ikm, 'Content-Encoding: aes128gcm\0', 16), hk(salt, ikm, 'Content-Encoding: nonce\0', 12)); d.setAuthTag(tag);
  const p = Buffer.concat([d.update(ct), d.final()]); return { rs, l, tekst: p.subarray(0, -1).toString(), eind: p[p.length - 1] };
}
const s1 = run(['sleutel', K]), pub = s1.stdout.trim(), q = Buffer.from(pub, 'base64url');
t('sleutel maken', s1.status + ' ' + q.length + ' ' + q[0], '0 65 4'); t('sleutel blijft dezelfde', run(['sleutel', K]).stdout.trim(), pub); t('alleen leesbaar voor de Toon zelf', (fs.statSync(K).mode & 0o777).toString(8), '600');
{ const e = c.createECDH('prime256v1'); e.setPrivateKey(fs.readFileSync(K)); t('openbaar deel hoort bij de sleutel', u(e.getPublicKey()), pub); }
const vk = c.createPublicKey({ format: 'jwk', key: { kty: 'EC', crv: 'P-256', x: u(q.subarray(1, 33)), y: u(q.subarray(33)) } });
let goed = 0, tekens = 0, uniek = new Set(); const N = B.length > 1 ? 6 : 40;
for (let i = 0; i < N; i++) {
  const ec = c.createECDH('prime256v1'), auth = c.randomBytes(16); ec.generateKeys(); const m = JSON.stringify({ t: 'Rookmelder: ALARM', b: 'é€ "aan" \\ ' + 'x'.repeat(i * 70) });
  const r = run(['push', K, 'https://fcm.googleapis.com/fcm/send/abc:def-' + i, u(ec.getPublicKey()), u(auth), O], m); if (r.status !== 0) { console.log(r.status, r.stderr); continue; }
  const b = fs.readFileSync(O), x = lees(b, ec, auth); if (x.tekst === m && x.eind === 2 && x.rs === 4096 && x.l === 65) goed++; uniek.add(b.subarray(0, 86).toString('hex'));
  const a = /^vapid t=([\w-]+)\.([\w-]+)\.([\w-]+), k=([\w-]+)\n$/.exec(r.stdout), h = JSON.parse(Buffer.from(a[1], 'base64url')), p = JSON.parse(Buffer.from(a[2], 'base64url'));
  if (h.alg === 'ES256' && p.aud === 'https://fcm.googleapis.com' && p.exp > Date.now() / 1e3 && p.exp <= Date.now() / 1e3 + 86400 && a[4] === pub && c.verify('sha256', Buffer.from(a[1] + '.' + a[2]), { key: vk, dsaEncoding: 'ieee-p1363' }, Buffer.from(a[3], 'base64url'))) tekens++;
}
t(N + ' meldingen leesbaar op de telefoon', goed, N); t(N + ' handtekeningen kloppen', tekens, N); t('elke melding een eigen sleutel', uniek.size, N);
const ec = c.createECDH('prime256v1'); ec.generateKeys(); const P = u(ec.getPublicKey()), A = u(c.randomBytes(16)), E = 'https://push.example/x', mis = a => run(['push', K, ...a, O], 'x').status;
t('kwade invoer wordt geweigerd', [[E.replace('s:', ':'), P, A], [E + '"\nurl=x', P, A], [E, P.slice(2), A], [E, u(Buffer.concat([Buffer.from([4]), Buffer.alloc(64, 7)])), A], [E, P, 'kort'], [E, '$(id)', A], ['https:///x', P, A]].map(mis).join(''), '1111111');
t('lege tekst wordt geweigerd', run(['push', K, E, P, A, O], '').status, 1); t('te lange tekst wordt afgekapt, niet overschreven', lees((run(['push', K, E, P, A, O], 'y'.repeat(9000)), fs.readFileSync(O)), ec, Buffer.from(A, 'base64url')).tekst.length, 3000);
t('wekken: alleen adressen in huis', [run(['wek', '8.8.8.8']).status, run(['wek', '127.0.0.1; id']).status, run(['wek', '192.168.250.9']).status].join(''), '110'); t('zonder opdracht: uitleg', run([]).status, 2);
fs.writeFileSync(K, 'kort'); const k2 = run(['sleutel', K]).stdout.trim(); t('beschadigde sleutel wordt vervangen', k2.length === 87 && k2 !== pub, true);
fs.rmSync(W, { recursive: true }); console.log(`\n${G} geslaagd, ${F} mislukt`); process.exit(F ? 1 : 0);
