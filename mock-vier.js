// Nep-antwoorden voor de diensten die in versie 4 bijkwamen (cgi-bin/gezin, push, thuis, waak, vakantie): dezelfde regels als public/cgi-*.sh.
'use strict';
const crypto = require('crypto');
module.exports = function vier(S, now) {
  const fail = e => ({ ok: false, error: e }), ok = { ok: true }, nu = () => Math.floor(now() / 1000), ec = crypto.createECDH('prime256v1'); ec.generateKeys();
  const V = { thuis: { aan: 0, min: 20, vv: 0 }, pers: [], push: [], gezin: { aan: false, thuis: 'beheer', code: '', lijst: [], tel: [] }, vak: { warm: 0, wacht: 0 } }; S.vier = V;
  const ymd = d => { const t = new Date(now()); t.setDate(t.getDate() - d); return t.getFullYear() * 10000 + (t.getMonth() + 1) * 100 + t.getDate(); };
  // dertig dagen: 2 m3 gas plus 0,5 per graad onder de 18; gisteren koud, met veel was
  const D = [...Array(30)].map((_, i) => { const d = 30 - i, tb = d === 1 ? -3.5 : 2 + (d * 7) % 6, gas = Math.round(2000 + 500 * (18 - tb) + (d === 1 ? 900 : 0)), inn = d === 1 ? 12400 : 7600 + (d * 531) % 1500; return { dag: ymd(d), tb, gas, in: inn, uit: 0, tset: d === 1 ? 2040 : 1990, eg: gas * .00142, es: inn * .00028 }; });
  const uitleg = dag => { const i = dag ? D.findIndex(x => x.dag === +dag) : D.length - 1, u = D[i]; if (!u) return { n: 0 }; const H = D.slice(Math.max(0, i - 28), i), n = H.length, g = k => H.reduce((a, x) => a + x[k], 0) / n, b = { n, dag: u.dag, gas: u.gas, in: u.in, uit: 0, tbuiten: u.tb, tset: u.tset, tin: u.tset, kosten: +(u.eg + u.es).toFixed(2) }; if (n < 5) return b;
    const pg = .00142, weer = n < 8 ? null : 500 * (g('tb') - u.tb), st = (u.tset - g('tset')) / 100, stand = weer == null ? null : Math.abs(st) >= .2 ? 500 * st : 0; return { ...b, helling: weer == null ? null : 500, gewoon: { gas: Math.round(g('gas')), in: Math.round(g('in')), uit: 0, tbuiten: +g('tb').toFixed(1), tset: Math.round(g('tset')), kosten: +(g('eg') + g('es')).toFixed(2) }, delen: { weer: weer == null ? null : weer * pg, stand: stand == null ? null : stand * pg, gas: (u.gas - g('gas') - (weer || 0) - (stand || 0)) * pg, gasprijs: 0, stroom: (u.in - g('in')) * .00028, stroomprijs: 0 } }; };
  const rol = q => { const G = V.gezin; if (!G.aan) return 'beheer'; if (q.sl && G.tel.some(t => t.sl === q.sl)) return 'beheer'; return process.env.MOCK_ROL || G.thuis; };
  const NODIG = { 'gezin:wie': 0, 'gezin:code': 0, 'thuis:get': 1, 'waak:get': 1, 'waak:dag': 1, 'vakantie:get': 1, 'push:get': 1, 'push:aan': 1, 'push:uit': 1, 'push:soort': 1, 'push:test': 1, 'thuis:erbij': 2, 'vakantie:set': 2 }, NIV = { geen: 0, kijken: 1, bedienen: 2, beheer: 3 };
  return (name, q) => {
    const r = rol(q); if (NIV[r] < (NODIG[name + ':' + q.op] ?? 3)) return fail('Dat mag je niet met jouw rechten (' + r + '). Vraag het de beheerder.');
    const T = V.thuis, G = V.gezin;
    switch (name + ':' + q.op) {
      case 'thuis:get': return { ok: true, ...T, hier: true, staat: !T.aan ? 'uit' : V.pers.some(p => p.thuis) ? 'thuis' : 'weg', tekst: T.aan ? V.pers.some(p => p.thuis) ? V.pers.filter(p => p.thuis).map(p => p.naam).join(', ') : 'Iedereen is weg, de verwarming staat op Weg.' : 'Staat uit', gewoon: T.vv ? 1055 : '', keer: 4, personen: V.pers };
      case 'thuis:erbij': if (!q.naam) return fail('Vul een naam in'); if (V.pers.some(p => p.ik)) return fail('Deze telefoon staat er al bij'); V.pers.push({ id: crypto.randomBytes(4).toString('hex'), naam: q.naam.slice(0, 24), ik: true, thuis: true, gezien: nu(), meld: '', sleutel: crypto.randomBytes(10).toString('hex') }); return ok;
      case 'thuis:weg': V.pers = V.pers.filter(p => p.id !== q.id); return ok;
      case 'thuis:set': { if (q.aan === '1' && !V.pers.length) return fail('Voeg eerst minstens een telefoon toe'); for (const k of ['aan', 'min', 'vv']) if (q[k] != null) T[k] = +q[k]; return ok; }
      case 'waak:get': return { ok: true, plaats: true, prijs: true, uitleg: uitleg(), dagen: D.map(x => [x.dag, x.gas, x.in, +(x.eg + x.es).toFixed(2), x.tb]), ketel: [{ id: 'aan', staat: 'ok', tekst: 'De ketel springt 3,1 keer per stookuur aan, net als anders.' }, { id: 'druk', staat: 'let', tekst: 'De CV-druk zakt langzaam: nu 1,3 bar. Over ongeveer 12 dagen is hij onder de 1 bar. Vul op tijd bij.' }, { id: 'gas', staat: 'ok', tekst: 'Je gasverbruik past bij het weer (+4%).' }], nu: '' };
      case 'waak:dag': return { ok: true, uitleg: uitleg(q.d) };
      case 'vakantie:get': return { ok: true, ...V.vak, terug: null, vooraf: 400, snelheid: 120, geleerd: true };
      case 'vakantie:set': for (const k of ['warm', 'wacht']) if (q[k] != null) V.vak[k] = +q[k]; return ok;
      case 'push:get': { const p = V.push.find(x => x.id === q.id); return { ok: true, sleutel: ec.getPublicKey('base64url'), aan: !!p, uit: p ? p.uit : '', aantal: V.push.length }; }
      case 'push:aan': { const id = crypto.randomBytes(16).toString('hex'); V.push.push({ id, ep: q.ep, uit: '' }); return { ok: true, id }; }
      case 'push:uit': V.push = V.push.filter(x => x.id !== q.id); return ok;
      case 'push:soort': { const p = V.push.find(x => x.id === q.id); if (!p) return fail('Deze telefoon is niet aangemeld'); p.uit = String(q.uit || '').replace(/,/g, ' '); return ok; }
      case 'push:test': return V.push.some(x => x.id === q.id) ? ok : fail('Deze telefoon is niet aangemeld');
      case 'gezin:wie': return { ok: true, aan: G.aan, rol: r, wie: '', via: 'thuis' };
      case 'gezin:get': return { ok: true, aan: G.aan, code: !!G.code, thuis: G.thuis, ik: '', via: 'thuis', poort: G.aan, lijst: G.lijst, bekend: [{ login: 'ouder@voorbeeld.nl', naam: 'Ouder' }, { login: 'kind@voorbeeld.nl', naam: 'Kind' }], telefoons: G.tel.map(t => ({ naam: t.naam, datum: '2027-01-01' })) };
      case 'gezin:set': { if (q.aan === '1' && !G.code && !/^\d{4,12}$/.test(q.code || '')) return fail('Kies eerst een code van minstens 4 cijfers, zodat jij altijd beheerder kunt zijn'); let sl = ''; if (q.code) { G.code = q.code; G.tel = []; if (q.aan === '1') { sl = crypto.randomBytes(16).toString('hex'); G.tel.push({ sl, naam: 'Deze telefoon' }); } } G.aan = q.aan === '1'; G.thuis = q.thuis; G.lijst = []; for (let i = 1; i <= 12; i++) if (q['l' + i]) G.lijst.push({ login: q['l' + i], rol: q['r' + i], naam: q['n' + i] || '' }); G.lijst.push({ login: '*', rol: q.alg, naam: '' }); return { ok: true, aan: G.aan, sleutel: sl }; }
      case 'gezin:code': { if (q.code !== G.code) return fail('De code klopt niet'); const sl = crypto.randomBytes(16).toString('hex'); G.tel.push({ sl, naam: q.naam || '' }); return { ok: true, sleutel: sl }; }
      case 'gezin:vergeet': G.tel.splice(+q.nr - 1, 1); return ok;
      default: return fail('op niet toegestaan');
    }
  };
};
