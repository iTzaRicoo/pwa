// Nep-Toon en nep-Open-Meteo voor test/klimaat.test.sh. Alles komt uit bestanden in de testmap, zodat de
// test de toestand per stap kan zetten:
//   ti.json   antwoord van getThermostatInfo     ot.txt    antwoord van printTableInfo
//   meteo.json  antwoord van Open-Meteo (ontbreekt: HTTP 500)
// setSetpoint zet currentSetpoint (en programState 1 -> 2, zoals de Toon) en schrijft setpoint.log.
// Gebruik: node test/fake/toonklimaat.js <map> <poort>
'use strict';
const http = require('http'), fs = require('fs'), path = require('path');
const W = process.argv[2], PORT = +process.argv[3];
const rd = f => { try { return fs.readFileSync(path.join(W, f), 'utf8'); } catch { return null; } };
http.createServer((q, r) => {
  const u = new URL(q.url, 'http://x'), a = u.searchParams.get('action');
  const send = (code, body, type = 'application/json') => { r.writeHead(code, { 'Content-Type': type }); r.end(body); };
  if (u.pathname.endsWith('/meteo')) {
    fs.appendFileSync(path.join(W, 'meteo.log'), u.search + '\n');
    const m = rd('meteo.json'); return m == null ? send(500, 'fout') : send(200, m);
  }
  if (u.pathname.endsWith('/happ_thermstat')) {
    if (a === 'getThermostatInfo') { const t = rd('ti.json'); return t == null ? send(500, '') : send(200, t); }
    if (a === 'printTableInfo') return send(200, rd('ot.txt') || '[]', 'text/plain');
    if (a === 'setSetpoint') {
      const v = u.searchParams.get('Setpoint'), j = JSON.parse(rd('ti.json'));
      fs.appendFileSync(path.join(W, 'setpoint.log'), v + '\n');
      j.currentSetpoint = String(v); if (j.programState === '1') j.programState = '2';
      fs.writeFileSync(path.join(W, 'ti.json'), JSON.stringify(j)); return send(200, '{"result":"ok"}');
    }
  }
  send(404, 'niet gevonden', 'text/plain');
}).listen(PORT, '127.0.0.1');
