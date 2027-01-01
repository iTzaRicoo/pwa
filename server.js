// Zero-dependency server: serveert de PWA en stuurt /api/* (whitelist) door naar de Toon.
//   TOON_URL=http://192.168.1.10 node server.js     -> echte Toon
//   MOCK=1 node server.js                            -> gesimuleerde Toon (mock-toon.js), om te testen
//   MOCK_FIXTURES=diagnose.json                      -> mock geeft de echte antwoorden uit een Diagnose-download
// Optioneel: AUTH_USER/AUTH_PASS (wachtwoord voor de proxy), CGI_TOKEN (token van de Toon,
// /mnt/data/toon-pwa/token; dan werken Ketel en installatie, Boost en Buitenshuis ook via de proxy).
'use strict';
const http = require('http'), fs = require('fs'), path = require('path'), crypto = require('crypto');
const TOON = (process.env.TOON_URL || 'http://192.168.1.10').replace(/\/$/, '');
const CGI = (process.env.CGI_URL || process.env.BXT_URL || TOON.replace(/:\d+$/, '') + ':8099').replace(/\/$/, '') + '/cgi-bin/';
const PORT = +process.env.PORT || 8080, PUB = path.join(__dirname, 'public');
const MOCK = process.env.MOCK === '1' ? require('./mock-toon').createMockToon({ fixtures: process.env.MOCK_FIXTURES, smokeAlarm: process.env.MOCK_SMOKE, smokeBat: process.env.MOCK_SMOKE_BAT && +process.env.MOCK_SMOKE_BAT, pressure: process.env.MOCK_PRESSURE && +process.env.MOCK_PRESSURE }) : null;
const TOKEN = process.env.CGI_TOKEN || (MOCK ? MOCK.token : '');
const AUTH = process.env.AUTH_USER && process.env.AUTH_PASS ? 'Basic ' + Buffer.from(process.env.AUTH_USER + ':' + process.env.AUTH_PASS).toString('base64') : null;

// Alleen deze paden gaan naar de Toon (zie ENDPOINTS.md)
const OK = /^\/(happ_thermstat|happ_pwrusage|hdrv_zwave|hcb_rrd|hcb_config)(\?|$)|^\/tsc\/sensors(\?|$)|^\/boilerstatus\/boilervalues\.txt(\?|$)|^\/cgi\/(bxt|ts|app|hw|slim|klimaat|gezin|push|thuis|waak|vakantie|update)(\?|$)/;
const MIME = { '.html': 'text/html;charset=utf-8', '.js': 'text/javascript', '.css': 'text/css', '.json': 'application/json',
  '.webmanifest': 'application/manifest+json', '.png': 'image/png', '.svg': 'image/svg+xml', '.ttf': 'font/ttf', '.txt': 'text/plain;charset=utf-8', '.log': 'text/plain', '.pem': 'text/plain' };

function body(req) {
  return new Promise((res, rej) => { let b = ''; req.on('data', c => { b += c; if (b.length > 65536) { rej(new Error('te groot')); req.destroy(); } });
    req.on('end', () => res(b)); req.on('error', rej); });
}
const eq = (a, b) => { const x = Buffer.from(a || ''), y = Buffer.from(b || ''); return x.length === y.length && crypto.timingSafeEqual(x, y); };
// token van de app vervangen door dat van de Toon (de app kent het in proxy-modus niet)
const withTok = q => q.replace(/(^|&)tok=[^&]*/g, '').replace(/^&/, '') + (TOKEN ? (q ? '&' : '') + 'tok=' + encodeURIComponent(TOKEN) : '');

async function handle(req, res) {
  if (AUTH && !eq(req.headers.authorization, AUTH)) { res.writeHead(401, { 'WWW-Authenticate': 'Basic realm="Toon"' }); return res.end('inloggen nodig'); }
  const u = req.url || '/';
  if (u.startsWith('/api/')) {
    const p = u.slice(4);
    if (!['GET', 'POST'].includes(req.method) || !OK.test(p)) { res.writeHead(403); return res.end('forbidden'); }
    const b = req.method === 'POST' ? await body(req) : '';
    const i = p.indexOf('?'), pth = i < 0 ? p : p.slice(0, i), q0 = i < 0 ? '' : p.slice(i + 1);
    const isCgi = pth.startsWith('/cgi/'), q = isCgi ? withTok(q0) : q0;
    if (MOCK) {
      const r = MOCK.request(isCgi ? '/cgi-bin/' + pth.slice(5) : pth, [q, b].filter(Boolean).join('&'));
      res.writeHead(r.status, { 'Content-Type': r.type, 'Cache-Control': 'no-store' }); return res.end(r.body);
    }
    const target = isCgi ? CGI + pth.slice(5) + (q ? '?' + q : '') : TOON + p;
    try {
      const r = await fetch(target, { method: req.method, body: req.method === 'POST' ? b : undefined,
        headers: req.method === 'POST' ? { 'Content-Type': 'application/x-www-form-urlencoded' } : undefined, signal: AbortSignal.timeout(isCgi ? 120000 : 20000) });
      res.writeHead(r.status, { 'Content-Type': r.headers.get('content-type') || 'application/json', 'Cache-Control': 'no-store' });
      return res.end(Buffer.from(await r.arrayBuffer()));
    } catch (e) { res.writeHead(502); return res.end('toon onbereikbaar'); }
  }
  let f; try { f = decodeURIComponent(u.split('?')[0]); } catch { res.writeHead(400); return res.end('ongeldige url'); }
  f = path.normalize(f); if (f === '/' || f === '\\') f = '/index.html';
  if (f === '/config.js') {   // in proxy/mock-modus lopen alle Toon-aanroepen via /api
    const c = fs.readFileSync(path.join(PUB, 'config.js'), 'utf8');
    res.writeHead(200, { 'Content-Type': MIME['.js'], 'Cache-Control': 'no-store' });
    return res.end(c + "\nCFG.api='/api';CFG.cgi='/api/cgi/';CFG.proxy=1;" + (MOCK ? 'CFG.mock=1;' : ''));
  }
  if (f === '/tpwa.token') { res.writeHead(404); return res.end(); }   // proxy zet het token zelf
  if (f === '/climate.log' && MOCK) { res.writeHead(200, { 'Content-Type': 'text/plain' }); return res.end(MOCK.climateLog()); }
  const fp = path.join(PUB, f);
  if (!fp.startsWith(PUB + path.sep) || !fs.existsSync(fp) || fs.statSync(fp).isDirectory() || /\.sh$|notify\.conf/.test(fp)) { res.writeHead(404); return res.end('niet gevonden'); }
  res.writeHead(200, { 'Content-Type': MIME[path.extname(fp)] || 'application/octet-stream' });
  fs.createReadStream(fp).on('error', () => res.end()).pipe(res);
}

const srv = http.createServer((req, res) => {
  handle(req, res).catch(e => { console.error('fout:', e && e.message); if (!res.headersSent) res.writeHead(500); try { res.end('serverfout'); } catch {} });
});
srv.on('clientError', (e, sock) => { try { sock.end('HTTP/1.1 400 Bad Request\r\n\r\n'); } catch {} });
process.on('uncaughtException', e => console.error('onverwacht:', e && e.message));
process.on('unhandledRejection', e => console.error('onverwacht:', e && e.message));
srv.listen(PORT, () => console.log('Toon PWA op :' + PORT + ' -> ' + (MOCK ? 'MOCK-Toon' : TOON) + (AUTH ? ' (met wachtwoord)' : '')));
