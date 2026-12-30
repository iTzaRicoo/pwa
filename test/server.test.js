#!/usr/bin/env node
// Robuustheid van server.js: kapotte URL's, padtraversal, wachtwoord, token in proxy-modus.
'use strict';
const assert = require('assert'), { spawn } = require('child_process'), path = require('path');
const sleep = ms => new Promise(r => setTimeout(r, ms));
async function start(env, port) {
  const p = spawn(process.execPath, [path.join(__dirname, '..', 'server.js')], { env: { ...process.env, ...env, PORT: String(port) }, stdio: 'pipe' });
  for (let i = 0; i < 50; i++) { try { await fetch(`http://127.0.0.1:${port}/`); return p; } catch { await sleep(100); } }
  throw new Error('server start niet');
}
const raw = (port, line) => new Promise(res => { const s = require('net').connect(port, '127.0.0.1', () => s.end(line + '\r\nHost: x\r\n\r\n')); let d = ''; s.on('data', c => d += c); s.on('close', () => res(d)); s.on('error', () => res('')); });
let pass = 0, fail = 0;
async function t(n, f) { try { await f(); pass++; console.log('  ✓  ' + n); } catch (e) { fail++; console.log('  ✗  ' + n + '\n       ' + e.message); } }
(async () => {
  console.log('server.js');
  const p = await start({ MOCK: '1' }, 8191);
  await t('kapotte URL geeft 400 en server blijft draaien', async () => {
    const r = await raw(8191, 'GET /%E0%A4%A HTTP/1.1'); assert.ok(/400/.test(r.split('\n')[0]), r.slice(0, 40));
    assert.strictEqual((await fetch('http://127.0.0.1:8191/')).status, 200); });
  await t('padtraversal geweigerd', async () => { const r = await raw(8191, 'GET /../server.js HTTP/1.1'); assert.ok(!/require\(/.test(r)); });
  await t('shellscripts en token niet via de proxy', async () => {
    assert.strictEqual((await fetch('http://127.0.0.1:8191/update.sh')).status, 404);
    assert.strictEqual((await fetch('http://127.0.0.1:8191/tpwa.token')).status, 404); });
  await t('alleen whitelist naar de Toon', async () => assert.strictEqual((await fetch('http://127.0.0.1:8191/api/etc/passwd')).status, 403));
  await t('proxy zet het token zelf voor cgi', async () => { const j = await (await fetch('http://127.0.0.1:8191/api/cgi/bxt?op=ping')).json(); assert.strictEqual(j.ok, true); });
  await t('proxy vervangt een meegestuurd token', async () => { const j = await (await fetch('http://127.0.0.1:8191/api/cgi/bxt?op=ping&tok=fout')).json(); assert.strictEqual(j.ok, true); });
  p.kill();
  const q = await start({ MOCK: '1', AUTH_USER: 'rico', AUTH_PASS: 'geheim' }, 8192).catch(() => null);
  await t('wachtwoord verplicht als AUTH_USER/AUTH_PASS gezet zijn', async () => {
    assert.strictEqual((await fetch('http://127.0.0.1:8192/api/happ_thermstat?action=getThermostatInfo')).status, 401);
    const ok = await fetch('http://127.0.0.1:8192/api/happ_thermstat?action=getThermostatInfo', { headers: { Authorization: 'Basic ' + Buffer.from('rico:geheim').toString('base64') } });
    assert.strictEqual(ok.status, 200); });
  if (q) q.kill();
  console.log(`\n${pass} geslaagd, ${fail} mislukt`); process.exit(fail ? 1 : 0);
})();
