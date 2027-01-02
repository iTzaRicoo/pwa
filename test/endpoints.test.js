#!/usr/bin/env node
// Endpointtest voor Toon op Afstand.
//   node test/endpoints.test.js                      -> alles tegen de gesimuleerde Toon (lezen + schrijven)
//   node test/endpoints.test.js http://192.168.1.10   -> alleen LEZEN tegen je echte Toon (verandert niets)
//   node test/endpoints.test.js http://192.168.1.10 --write
//        -> ook schrijftests op de echte Toon; elke test zet de oude waarde daarna terug
//   Voor de app-diensten op poort 8099 is het token nodig: --app=/pwa/ (map van de app op de Toon,
//   het token wordt dan uit tpwa.token gelezen) of TOON_TOKEN=<token>.
'use strict';
const assert = require('assert');
const { createMockToon } = require('../mock-toon');

const base = process.argv[2] && /^https?:/.test(process.argv[2]) ? process.argv[2].replace(/\/$/, '') : null;
const WRITE = !base || process.argv.includes('--write');
const CGIB = base ? base.replace(/:\d+$/, '') + ':8099' : null;
const APP = (process.argv.find(a => a.startsWith('--app=')) || '').slice(6);
let TOKEN = process.env.TOON_TOKEN || '';
const mock = base ? null : createMockToon();

async function get(path) {
  if (mock) {
    const i = path.indexOf('?'), r = mock.request(i < 0 ? path : path.slice(0, i), i < 0 ? '' : path.slice(i + 1));
    return { status: r.status, text: r.body };
  }
  const url = path.startsWith('/cgi-bin/') ? CGIB + path : base + path;
  const r = await fetch(url, { signal: AbortSignal.timeout(15000) });
  return { status: r.status, text: await r.text() };
}
const json = async p => { const r = await get(p); assert.strictEqual(r.status, 200, p + ' HTTP ' + r.status); return JSON.parse(r.text); };
const ok = async p => { const j = await json(p); assert.strictEqual(j.result, 'ok', p + ' -> ' + JSON.stringify(j).slice(0, 200)); return j; };
const enc = encodeURIComponent, sleep = ms => new Promise(r => setTimeout(r, ms));

let pass = 0, fail = 0, skip = 0;
async function t(name, fn, { write = false, optional = false } = {}) {
  if (write && !WRITE) { skip++; console.log('  -  ' + name + ' (overgeslagen: schrijftest)'); return; }
  try { await fn(); pass++; console.log('  ✓  ' + name); }
  catch (e) { if (optional) { skip++; console.log('  ~  ' + name + ' (niet aanwezig: ' + (e.message || e).toString().slice(0, 90) + ')'); } else { fail++; console.log('  ✗  ' + name + '\n       ' + (e.message || e)); } }
}

(async () => {
  console.log('Toon-endpointtest tegen ' + (base || 'MOCK-Toon') + (WRITE ? ' (lezen + schrijven)' : ' (alleen lezen)'));
  if (mock) TOKEN = mock.token;
  else if (!TOKEN && APP) { try { TOKEN = (await (await fetch(base + APP.replace(/\/?$/, '/') + 'tpwa.token')).text()).trim(); } catch {} }
  const now = Math.floor(Date.now() / 1000), mid = (() => { const d = new Date(); d.setHours(0, 0, 0, 0); return Math.floor(d / 1000); })();

  console.log('\nhapp_thermstat');
  let info;
  await t('getThermostatInfo', async () => { info = await ok('/happ_thermstat?action=getThermostatInfo');
    for (const k of ['currentTemp', 'currentSetpoint', 'programState', 'activeState', 'nextTime', 'burnerInfo']) assert.ok(k in info, 'veld ' + k); });
  await t('getStateValue', async () => { const j = await ok('/happ_thermstat?action=getStateValue&stateId=1'); assert.ok(+j.stateValue > 0); }, { optional: !!base });
  await t('GetHolidays', async () => { const j = await ok('/happ_thermstat?action=GetHolidays'); assert.ok(Array.isArray(j.entry || [])); });
  await t('setSetpoint + terugzetten', async () => {
    const before = await ok('/happ_thermstat?action=getThermostatInfo'), sp = +before.currentSetpoint, ps = +before.programState, as = +before.activeState;
    await ok('/happ_thermstat?action=setSetpoint&Setpoint=' + (sp + 50)); await sleep(base ? 1500 : 0);
    assert.strictEqual(+(await json('/happ_thermstat?action=getThermostatInfo')).currentSetpoint, sp + 50);
    if (ps === 1 || ps === 2) await ok(`/happ_thermstat?action=changeSchemeState&state=${ps === 1 ? 1 : 2}${as >= 0 ? '&temperatureState=' + as : ''}`);
    else await ok('/happ_thermstat?action=setSetpoint&Setpoint=' + sp);
  }, { write: true });
  await t('roomSetpoint (naam van de mobiele site)', async () => {
    const sp = +(await json('/happ_thermstat?action=getThermostatInfo')).currentSetpoint;
    await ok('/happ_thermstat?action=roomSetpoint&Setpoint=' + sp);
  }, { write: true });
  await t('changeSchemeState stand + programma', async () => {
    const b = await json('/happ_thermstat?action=getThermostatInfo');
    await ok('/happ_thermstat?action=changeSchemeState&state=2&temperatureState=0'); await sleep(base ? 1500 : 0);
    assert.strictEqual(+(await json('/happ_thermstat?action=getThermostatInfo')).activeState, 0);
    await ok(`/happ_thermstat?action=changeSchemeState&state=${+b.programState === 0 ? 0 : 1}&temperatureState=${Math.max(0, +b.activeState)}`);
  }, { write: true });
  await t('updateStateValue + terugzetten', async () => {
    const st = await json('/hcb_config?action=getObjectConfigTree&package=happ_thermstat&internalAddress=thermostatStates');
    const s3 = +st.states[0].state.find(s => s.id[0] === '3').tempValue[0];
    await ok(`/happ_thermstat?action=updateStateValue&stateId=3&newValue=${s3 + 50}`); await sleep(base ? 1000 : 0);
    const st2 = await json('/hcb_config?action=getObjectConfigTree&package=happ_thermstat&internalAddress=thermostatStates');
    assert.strictEqual(+st2.states[0].state.find(s => s.id[0] === '3').tempValue[0], s3 + 50);
    await ok(`/happ_thermstat?action=updateStateValue&stateId=3&newValue=${s3}`);
  }, { write: true });
  await t('SetHoliday / RemoveHoliday', async () => {
    const H = (await ok('/happ_thermstat?action=GetHolidays')).entry || [];
    if (base && H.length) throw new Error('er staat al een vakantie gepland; test overgeslagen om die niet te overschrijven');
    const st = await json('/hcb_config?action=getObjectConfigTree&package=happ_thermstat&internalAddress=thermostatStates');
    const s4 = (st.states[0].state.find(s => s.id[0] === '4') || { tempValue: ['600'] }).tempValue[0];
    const a = now + 30 * 86400, b = a + 86400;
    await ok(`/happ_thermstat?action=SetHoliday&startTimeT=${a}&endTimeT=${b}&setpoint=1200`); await sleep(base ? 1000 : 0);
    const L = (await ok('/happ_thermstat?action=GetHolidays')).entry; const e = L.find(x => +x.startTimeT === a && +x.endTimeT === b);
    assert.ok(e, 'vakantie niet teruggelezen');
    await ok('/happ_thermstat?action=RemoveHoliday&entryId=' + enc(e.entryId)); await sleep(base ? 1000 : 0);
    assert.ok(!((await ok('/happ_thermstat?action=GetHolidays')).entry || []).some(x => x.entryId === e.entryId), 'niet verwijderd');
    await get(`/happ_thermstat?action=updateStateValue&stateId=4&newValue=${s4}`);   // SetHoliday zet stand 4; terugzetten
  }, { write: true });

  console.log('\nhcb_config');
  let prog;
  await t('getObjectConfigTree thermostatStates', async () => { const j = await json('/hcb_config?action=getObjectConfigTree&package=happ_thermstat&internalAddress=thermostatStates');
    assert.ok(j.states[0].state.length >= 4); });
  await t('getObjectConfigTree thermostatProgram', async () => { prog = await json('/hcb_config?action=getObjectConfigTree&package=happ_thermstat&internalAddress=thermostatProgram');
    assert.ok(prog.uuid && prog.uuid[0]); assert.ok(prog.schedule[0].entry.some(e => e.type[0] === 'weekly_recurring')); });
  await t('setObjectConfig: programma ongewijzigd terugschrijven en teruglezen', async () => {
    const W = prog.schedule[0].entry.filter(e => e.type[0] === 'weekly_recurring'), O = prog.schedule[0].entry.filter(e => e.type[0] !== 'weekly_recurring');
    const esc = v => String(v).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
    const tag = (k, v) => `<${k}>${esc(v)}</${k}>`;
    const xml = '<Config><device>' + tag('package', 'happ_thermstat') + tag('uuid', prog.uuid[0]) + tag('type', 'program') + tag('internalAddress', 'thermostatProgram') + tag('visibility', (prog.visibility || ['1'])[0]) +
      '<schedule>' + W.concat(O).map(e => `<entry type="${esc(e.type[0])}">` + Object.keys(e).map(k => e[k].map(v => tag(k, v)).join('')).join('') + '</entry>').join('') + '</schedule></device></Config>';
    await ok('/hcb_config?action=setObjectConfig&config=' + enc(xml)); await sleep(base ? 1500 : 0);
    const back = await json('/hcb_config?action=getObjectConfigTree&package=happ_thermstat&internalAddress=thermostatProgram');
    const key = p => JSON.stringify(p.schedule[0].entry.filter(e => e.type[0] === 'weekly_recurring').map(e => [e.startDayOfWeek[0], e.startHour[0], e.startMin[0], e.targetState[0]]).sort());
    assert.strictEqual(key(back), key(prog));
  }, { write: true });
  await t('setObjectConfig: zonder <Config> doet de Toon niets', async () => {
    const before = await json('/hcb_config?action=getObjectConfigTree&package=happ_thermstat&internalAddress=thermostatProgram');
    await json('/hcb_config?action=setObjectConfig&config=' + enc('<device><uuid>x</uuid></device>'));
    const after = await json('/hcb_config?action=getObjectConfigTree&package=happ_thermstat&internalAddress=thermostatProgram');
    assert.deepStrictEqual(after.schedule, before.schedule);
  }, { write: true });

  console.log('\nhapp_pwrusage / hdrv_zwave');
  await t('GetCurrentUsage', async () => { const j = await ok('/happ_pwrusage?action=GetCurrentUsage'); assert.ok(j.powerUsage && 'value' in j.powerUsage); });
  let dev;
  await t('getDevices.json', async () => { dev = await json('/hdrv_zwave?action=getDevices.json'); assert.ok(typeof dev === 'object'); });
  await t('rookmelder: velden AlarmStatus en CurrentBatteryLevel', async () => { const r = Object.values(dev || {}).find(d => /^FGSD/.test(d.type || '')); if (!r) throw new Error('geen rookmelder');
    assert.ok('AlarmStatus' in r && 'CurrentBatteryLevel' in r, 'velden: ' + Object.keys(r).join(',')); }, { optional: !!base });
  await t('basicCommand + GetBasic (stekker aan/uit en terug)', async () => {
    const p = Object.values(dev || {}).find(d => d.TargetStatus != null && !/^HAE_METER|^elec_|^gas/.test(d.type || ''));
    if (!p) throw new Error('geen Z-Wave-stekker');
    const s = p.TargetStatus === '1' ? 1 : 0;
    await ok(`/hdrv_zwave?action=basicCommand&uuid=${enc(p.uuid)}&state=${1 - s}`); await get(`/hdrv_zwave?action=GetBasic&waitForReponse=0&timeout=120&uuid=${enc(p.uuid)}`);
    await sleep(base ? 2000 : 0);
    await ok(`/hdrv_zwave?action=basicCommand&uuid=${enc(p.uuid)}&state=${s}`);
  }, { write: true, optional: !!base });

  console.log('\nhcb_rrd');
  const rrd = (l, r, f) => json(`/hcb_rrd?action=getRrdData&loggerName=${l}&rra=${r}&readableTime=1&nullForNaN=1&from=${f}`);
  const nums = o => Object.values(o).filter(v => typeof v === 'number');
  for (const [l, r, f, opt] of [['elec_quantity_nt', '5yrhours', mid, 1], ['elec_quantity_lt', '5yrhours', mid, 1], ['gas_quantity', '5yrhours', mid, 1], ['gas_quantity', '10yrdays', mid - 7 * 86400, 1],
    ['elec_quantity_nt_produ', '10yrdays', mid - 7 * 86400, 1], ['elec_solar_flow', '5min', now - 900, 1], ['elec_produ_flow', '5min', now - 900, 1], ['water_quantity', '10yrhours', mid, 1],
    ['thermstat_realTemps', '30days', now - 1800, 0], ['thermstat_boilerTemp', '30days', now - 1800, 1], ['thermstat_boilerChPressure', '30days', now - 1800, 1], ['boiler_burner_minutes', '5yrhours', mid, 1]])
    await t(`getRrdData ${l} (${r})`, async () => { const o = await rrd(l, r, f); assert.ok(o.result !== 'error', o.error); assert.ok(nums(o).length > 0, 'geen waarden'); }, { optional: !!base && !!opt });
  await t('getRrdData onbekende logger geeft nette fout', async () => { const o = await rrd('bestaat_niet', '5min', now - 900); assert.strictEqual(o.result, 'error'); });

  console.log('\nBestanden van ToonStore-apps');
  await t('/tsc/sensors (Toon 2, tsc-script)', async () => { const j = await json('/tsc/sensors'); assert.ok('humidity' in j); }, { optional: !!base });
  await t('/boilerstatus/boilervalues.txt (Boilerstatus-app)', async () => { const j = await json('/boilerstatus/boilervalues.txt'); assert.ok('boilerPressure' in j); }, { optional: !!base });

  console.log('\nApp-diensten (cgi-bin op poort 8099, met token)');
  const cg = async (n, q) => { const j = await json(`/cgi-bin/${n}?${q}&tok=${enc(TOKEN)}`); assert.ok(j.ok, j.error || ('rc ' + j.rc + ' ' + j.out)); return j; };
  const bx = async q => (await cg('bxt', q)).out;
  await t('zonder token geweigerd', async () => { const j = await json('/cgi-bin/bxt?op=ping'); assert.strictEqual(j.ok, false); }, { optional: !!base });
  await t('met verkeerd token geweigerd', async () => { const j = await json('/cgi-bin/ts?op=info&tok=0000'); assert.strictEqual(j.ok, false); }, { optional: !!base });
  await t('ts info (model, firmware, kernel)', async () => { const j = await cg('ts', 'op=info'); assert.ok(j.kernel); console.log('       ' + j.model + ' ' + j.firmware + ', kernel ' + j.kernel + ', ' + j.memFreeMB + ' MB vrij, ' + j.diskFreeMB + ' MB opslag'); }, { optional: !!base });
  await t('ts status', async () => { const j = await cg('ts', 'op=status'); assert.ok(j.ts && 'installed' in j.ts); }, { optional: !!base });
  await t('Boost, BoostStatus en BoostStop', async () => {
    const sp = +(await json('/happ_thermstat?action=getThermostatInfo')).currentSetpoint;
    const b = await cg('bxt', 'op=Boost&delta=100&min=15'); assert.strictEqual(b.target, Math.min(3000, sp + 100));
    assert.strictEqual((await cg('bxt', 'op=BoostStatus')).active, true);
    await cg('bxt', 'op=BoostStop'); assert.strictEqual((await cg('bxt', 'op=BoostStatus')).active, false);
  }, { write: true, optional: !!base });
  await t('ping', () => bx('op=ping'), { optional: !!base });
  await t('GetTempOffset', async () => { const o = await bx('op=GetTempOffset'); assert.ok(/offset/.test(o), 'geen offset in antwoord: ' + o); }, { optional: !!base });
  await t('GetDhwSettings', () => bx('op=GetDhwSettings'), { optional: !!base });
  await t('GetKetel: vier antwoorden in een keer, gelijk aan los gevraagd', async () => { const k = await cg('bxt', 'op=GetKetel'); for (const o of ['GetTempOffset', 'GetDhwSettings', 'GetChSettings', 'GetBoilerType']) assert.ok(k[o] && /<.*>/.test(k[o]), o + ' ontbreekt'); const w = (s, n) => (s.match(new RegExp('<' + n + '>([^<]*)<')) || [])[1]; assert.strictEqual(w(k.GetChSettings, 'heatingType'), w(await bx('op=GetChSettings'), 'heatingType')); }, { optional: !!base });
  await t('GetChSettings', () => bx('op=GetChSettings'), { optional: !!base });
  await t('GetBoilerType', () => bx('op=GetBoilerType'), { optional: !!base });
  await t('weigert onbekende opdracht', async () => { const j = await json('/cgi-bin/bxt?op=RequestReboot&tok=' + enc(TOKEN)); assert.strictEqual(j.ok, false); }, { optional: !!base });
  await t('AdjustTempOffset ongewijzigd terugschrijven', async () => {
    const o = (await bx('op=GetTempOffset')).match(/<offset>([^<]*)</); if (!o) throw new Error('offset onleesbaar');
    await bx('op=AdjustTempOffset&offset=' + enc((+o[1]).toFixed(1)));
  }, { write: true, optional: !!base });

  console.log('\nApp-dienst: ToonStore, meldingen, logboek (cgi-bin/app)');
  await t('apps: geïnstalleerde apps en firmware', async () => { const j = await cg('app', 'op=apps'); assert.ok(Array.isArray(j.apps)); assert.ok('firmware' in j && 'tsc' in j && 'busy' in j); }, { optional: !!base });
  await t('repo: ToonRepo.xml van ToonSoftwareCollective', async () => { const j = await cg('app', 'op=repo'); assert.ok(/<repository>/.test(j.xml) && /<folder>toonstore<\/folder>/.test(j.xml)); }, { optional: !!base });
  await t('apply weigert ongeldige of te veel apps en het verwijderen van de ToonStore', async () => {
    for (const q of ['install=' + enc('a;reboot-1.0'), 'install=a-1,b-1,c-1,d-1', 'remove=toonstore', 'install=']) {
      const j = await json('/cgi-bin/app?op=apply&' + q + '&tok=' + enc(TOKEN)); assert.strictEqual(j.ok, false, q); }
  }, { optional: !!base });
  if (mock) await t('apply installeert een update via tsc', async () => {
    await cg('app', 'op=apply&install=boilerstatus-2.0.4'); assert.strictEqual((await cg('app', 'op=apps')).busy, true);
    const j = await json('/cgi-bin/app?op=apply&install=boilerstatus-2.0.4&tok=' + enc(TOKEN)); assert.strictEqual(j.ok, false, 'tweede opdracht moet wachten');
  });
  await t('notify_get geeft instellingen', async () => { const j = await cg('app', 'op=notify_get'); assert.ok('url' in j && j.NOTIFY_SMOKE !== undefined); }, { optional: !!base });
  await t('notify_set weigert onveilige waarden', async () => {
    for (const q of ['url=' + enc('https://ntfy.sh/a"$(reboot)'), 'url=' + enc('https://ntfy.sh/x'), 'LOW_TEMP=99999', 'LOW_PRESSURE=' + enc('1;reboot')]) {
      const j = await json('/cgi-bin/app?op=notify_set&' + q + '&tok=' + enc(TOKEN)); assert.strictEqual(j.ok, false, q); }
  }, { optional: !!base });
  if (mock) await t('notify_set + notify_test', async () => {
    await cg('app', 'op=notify_set&url=' + enc('https://ntfy.sh/toon-abcdef123456') + '&NOTIFY_WEEKLY=0');
    const j = await cg('app', 'op=notify_get'); assert.strictEqual(j.url, 'https://ntfy.sh/toon-abcdef123456'); assert.strictEqual(j.NOTIFY_WEEKLY, 0); assert.strictEqual(j.NOTIFY_SMOKE, 1);
    await cg('app', 'op=notify_test'); assert.ok(/Testbericht/.test((await cg('app', 'op=logs')).meldingen));
  });
  await t('logs', async () => { const j = await cg('app', 'op=logs'); assert.ok('meldingen' in j && 'tailscale' in j); }, { optional: !!base });

  console.log('\nHomeWizard P1 (cgi-bin/hw)');
  await t('hw get', async () => { const j = await cg('hw', 'op=get'); assert.ok('on' in j && 'ip' in j); }, { optional: !!base });
  await t('hw set weigert een ongeldig adres', async () => { const j = await json('/cgi-bin/hw?op=set&on=1&ip=' + enc('a;reboot') + '&tok=' + enc(TOKEN)); assert.strictEqual(j.ok, false); }, { optional: !!base });
  if (mock) await t('hw: aan, usage en rrd in Toon-vorm, weer uit', async () => {
    assert.strictEqual((await cg('hw', 'op=scan')).found[0].ip, '192.168.1.50');
    await cg('hw', 'op=set&on=1&ip=192.168.1.50');
    const u = await cg('hw', 'op=usage'); assert.strictEqual(u.powerUsage.value, 777); assert.ok(u.gasUsage.meterReading > 0);
    const f = Math.floor(Date.now() / 1000) - 7200, r = await cg('hw', 'op=rrd&loggerName=gas_quantity&rra=5yrhours&from=' + f);
    assert.ok(Object.keys(r.data).length >= 2);
    assert.deepStrictEqual((await cg('hw', 'op=rrd&loggerName=elec_solar_flow&rra=5min&from=' + f)).data, {});
    await cg('hw', 'op=set&on=0&ip=192.168.1.50'); assert.strictEqual((await cg('hw', 'op=get')).on, false);
  });

  console.log('\nNieuw in 3.5');
  await t('printTableInfo: OpenTherm-tabel', async () => { const r = await get('/happ_thermstat?action=printTableInfo'); assert.ok(/'dataId':'\d+'/.test(r.text)); }, { optional: !!base });
  await t('hcb_config getLocale', async () => { const j = await json('/hcb_config?action=getLocale'); assert.strictEqual(j.result, 'ok'); }, { optional: true });
  await t('GetDataSet thermostatInfo: hasBoilerFault', async () => { const j = await cg('bxt', 'op=GetDataSet&name=thermostatInfo'); assert.ok(/<hasBoilerFault>/.test(j.out)); }, { optional: !!base });
  await t('sensoren zonder tsc', async () => { const j = await cg('ts', 'op=sensors'); assert.ok(j.humidity > 0); }, { optional: !!base });
  await t('elec_quantity_nt_orig (van het net)', async () => { const j = await json('/hcb_rrd?action=getRrdData&loggerName=elec_quantity_nt_orig&rra=10yrdays&nullForNaN=1&from=' + (Math.floor(Date.now() / 1000) - 9 * 86400)); assert.ok(j.result !== 'error'); }, { optional: !!base });
  if (mock) await t('tarieven, sockets en watermeter', async () => {
    await cg('app', 'op=tarief_set&n=0,3&l=0.25&g=1.4&rn=0&rl=0&v=1'); assert.deepStrictEqual((await cg('app', 'op=tarief_get')).p, [0.3, 0.25, 1.4, 0, 0, 1]);
    await cg('hw', 'op=dev_add&ip=192.168.1.51&name=Lamp'); await cg('hw', 'op=switch&ip=192.168.1.51&on=0'); assert.strictEqual((await cg('hw', 'op=devs')).devs[0].on, false);
    const j = await json('/cgi-bin/hw?op=switch&ip=192.168.1.99&on=1&tok=' + enc(TOKEN)); assert.strictEqual(j.ok, false);
    await cg('hw', 'op=dev_del&ip=192.168.1.51');
  });

  if (mock) await t('slim: uurprijzen aan, prijzen per uur, onzin geweigerd', async () => {
    const S = q => json('/cgi-bin/slim?' + q.replace(/,/g, '%2C') + '&tok=' + enc(TOKEN));
    let j = await S('op=prijs_get'); assert.strictEqual(j.on, false); assert.ok(j.ebjaar[2027] > 0.1);
    assert.strictEqual((await S('op=prijs_set&aan=1&opslag=7')).ok, false);
    assert.ok((await S('op=prijs_set&aan=1&opslag=0,02&limiet=0.2')).ok);
    j = await S('op=prijs_get'); const u = Object.keys(j.uur).map(Number); assert.ok(j.on && j.opslag === 0.02 && u.length >= 48 && u.every(x => x % 3600 === 0));
  });
  if (mock) await t('slim: regels maken, volgorde, verwijderen', async () => {
    const S = q => json('/cgi-bin/slim?' + q + '&tok=' + enc(TOKEN)), z = await json('/hdrv_zwave?action=getDevices.json'), u = Object.values(z).find(d => d.TargetStatus != null).uuid;
    assert.strictEqual((await S('op=regel_set&soort=zon&type=hw&dev=1.2.3.4&p1=500')).ok, false);
    assert.strictEqual((await S('op=regel_set&soort=blok&type=zw&dev=' + u + '&p1=99')).ok, false);
    const a = await S('op=regel_set&soort=zon&type=zw&dev=' + u + '&name=A&p1=500'), b = await S('op=regel_set&soort=goedkoop&type=zw&dev=' + u + '&name=B&p1=3');
    await S('op=regel_op&id=' + b.id); let j = await S('op=regels'); assert.deepStrictEqual(j.regels.map(r => r.name), ['B', 'A']); assert.strictEqual(j.regels[0].plan.length, 3);
    await S('op=regel_del&id=' + a.id); await S('op=regel_del&id=' + b.id); assert.strictEqual((await S('op=regels')).regels.length, 0);
  });

  if (mock) {
    console.log('\nPWA-logica tegen de mock');
    await t('programma bewerken via setObjectConfig verandert alleen die dag', async () => {
      const p = await json('/hcb_config?action=getObjectConfigTree&package=happ_thermstat&internalAddress=thermostatProgram');
      const W = p.schedule[0].entry.filter(e => e.type[0] === 'weekly_recurring').map(e => ({ t: +e.startDayOfWeek[0] * 1440 + +e.startHour[0] * 60 + +e.startMin[0], s: +e.targetState[0] }));
      const W2 = W.filter(x => Math.floor(x.t / 1440) !== 3).concat([{ t: 3 * 1440 + 7 * 60, s: 1 }, { t: 3 * 1440 + 22 * 60, s: 2 }]).sort((a, b) => a.t - b.t);
      const x = W2.map((q, i) => { const n = W2[(i + 1) % W2.length]; return `<entry type="weekly_recurring"><type>weekly_recurring</type><startMin>${q.t % 60}</startMin><startHour>${Math.floor(q.t % 1440 / 60)}</startHour><startDayOfWeek>${Math.floor(q.t / 1440)}</startDayOfWeek><targetState>${q.s}</targetState><endMin>${n.t % 60}</endMin><endHour>${Math.floor(n.t % 1440 / 60)}</endHour><endDayOfWeek>${Math.floor(n.t / 1440)}</endDayOfWeek></entry>`; }).join('');
      await ok('/hcb_config?action=setObjectConfig&config=' + enc(`<Config><device><package>happ_thermstat</package><uuid>${p.uuid[0]}</uuid><type>program</type><internalAddress>thermostatProgram</internalAddress><visibility>1</visibility><schedule>${x}</schedule></device></Config>`));
      const b = await json('/hcb_config?action=getObjectConfigTree&package=happ_thermstat&internalAddress=thermostatProgram');
      const d3 = b.schedule[0].entry.filter(e => e.startDayOfWeek[0] === '3').map(e => e.startHour[0] + ':' + e.startMin[0] + '=' + e.targetState[0]);
      assert.deepStrictEqual(d3, ['7:0=1', '22:0=2']);
    });
  }

  console.log(`\n${pass} geslaagd, ${fail} mislukt, ${skip} overgeslagen of niet aanwezig`);
  process.exit(fail ? 1 : 0);
})();
