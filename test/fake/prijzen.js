// nep-EnergyZero (/ez) en nep-easyEnergy (/ee) plus drie nep-sockets, voor test/slim.test.sh
// Prijs (zonder btw): functie van de datum en het plaatselijke uur; stuurbestanden in map W:
//   EZ_UIT / EE_UIT = bron geeft fout; MORGEN = datum tot en met waar prijzen bestaan (JJJJ-MM-DD)
const http = require('http'), fs = require('fs'), path = require('path');
const W = process.argv[2], PORT = +process.argv[3];
const has = f => fs.existsSync(path.join(W, f)), rd = f => fs.readFileSync(path.join(W, f), 'utf8').trim();
// uren van een Nederlandse dag als epochs (23, 24 of 25 stuks)
const f = new Intl.DateTimeFormat('sv-SE', { timeZone: 'Europe/Amsterdam', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', hourCycle: 'h23' });
const loc = t => { const [d, h] = f.format(new Date(t * 1000)).split(' '); return { d, h: +h }; };
const hours = day => { const t0 = Date.parse(day + 'T00:00:00Z') / 1000 - 7200, o = []; for (let t = t0; t < t0 + 28 * 3600; t += 3600) if (loc(t).d === day) o.push(t); return o; };
const P = [.10, .09, .08, .07, .075, .09, .12, .20, .22, .18, .10, .04, -.01, -.02, .03, .09, .16, .25, .30, .26, .19, .15, .13, .11];
const price = t => P[loc(t).h];
const iso = t => new Date(t * 1000).toISOString().slice(0, 19) + 'Z';
http.createServer((q, r) => {
  const u = new URL(q.url, 'http://x'), J = (o, c = 200) => { r.writeHead(c, { 'Content-Type': 'application/json' }); r.end(JSON.stringify(o)); };
  fs.appendFileSync(path.join(W, 'prijs.log'), q.url + '\n');
  const max = has('MORGEN') ? rd('MORGEN') : '9999';
  if (u.pathname === '/ez') {
    if (has('EZ_UIT')) return J({ code: 13, message: 'stuk' }, 500);
    const [d, m, y] = u.searchParams.get('date').split('-'), day = `${y}-${m}-${d}`, gas = /GAS/.test(u.searchParams.get('energyType'));
    if (day > max) return J({ code: 5, message: 'geen prijzen' }, 404);
    const L = gas ? [hours(day)[0] + 6 * 3600] : hours(day), row = k => L.map(t => ({ start: iso(t), end: iso(t + 3600), price: { value: String(+((gas ? .66 : price(t)) * k).toFixed(10)) } }));
    return J({ interval: 'INTERVAL_HOUR', range: { start: iso(L[0]), end: iso(L[L.length - 1] + 3600) }, base: row(1), base_with_vat: row(1.21), all_in: row(2), all_in_with_vat: row(3) });
  }
  if (u.pathname === '/ee') {
    if (has('EE_UIT')) return J({}, 500);
    const a = u.searchParams.get('start'), b = u.searchParams.get('end'), prices = [];
    for (let t = Date.parse(a + 'T12:00:00Z'); t <= Date.parse(b + 'T12:00:00Z'); t += 864e5) { const day = new Date(t).toISOString().slice(0, 10); if (day > max) break;
      for (const h of hours(day)) { const l = loc(h), z = n => String(n).padStart(2, '0'); prices.push({ from: `${l.d}T${z(l.h)}:00:00.0000000`, until: 'x', price: price(h), priceIncVat: price(h) * 1.21, energyTax: .11085, unit: 'kWh', granularity: 'hour' }); } }
    return J({ providedAt: 'x', prices });
  }
  r.writeHead(404); r.end();
}).listen(PORT);
for (let i = 1; i <= 3; i++) { const sf = path.join(W, 'sk' + i); fs.writeFileSync(sf, '0');
  http.createServer((q, r) => {
    if (has('sk' + i + '_weg')) return q.socket.destroy();
    const J = (o, c = 200) => { r.writeHead(c); r.end(JSON.stringify(o)); };
    if (q.url === '/api/v1/state' && q.method === 'PUT') { let b = ''; q.on('data', d => b += d).on('end', () => { if (has('sk' + i + '_slot')) return J({ error: { id: 201 } }, 400); const o = JSON.parse(b); fs.writeFileSync(sf, o.power_on ? '1' : '0'); fs.appendFileSync(path.join(W, 'sk.log'), i + (o.power_on ? '+' : '-') + ' '); J(o); }); return; }
    if (q.url === '/api/v1/state') return J({ power_on: rd('sk' + i) === '1', switch_lock: false, brightness: 255 });
    r.writeHead(404); r.end();
  }).listen(PORT + i); }
