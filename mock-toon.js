// Gesimuleerde rooted Toon: dezelfde URL's, parameters en antwoordvormen als de echte Toon
// (lighttpd + mod_hcb_web op poort 80). Bedoeld om de PWA en test/endpoints.test.js te draaien
// zonder Toon. Bronnen per endpoint: zie ENDPOINTS.md.
'use strict';
const crypto = require('crypto');

const pad = n => String(n).padStart(2, '0');
// hcb_rrd met readableTime=1 gebruikt "dd-mm-jjjj uu:mm:ss" als sleutel
const rdt = d => `${pad(d.getDate())}-${pad(d.getMonth() + 1)}-${d.getFullYear()} ${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}`;
// "from"/"to" komen als unix-seconden of als "dd-mm-jjjj uu:mm"
function parseT(v, def) {
  if (v == null || v === '') return def;
  if (/^\d{9,11}$/.test(v)) return +v * 1000;
  const m = String(v).match(/^(\d{1,2})-(\d{1,2})-(\d{4})(?:[ T+](\d{1,2}):(\d{2})(?::(\d{2}))?)?/);
  if (!m) return def;
  return new Date(+m[3], +m[2] - 1, +m[1], +(m[4] || 0), +(m[5] || 0), +(m[6] || 0)).getTime();
}

function createMockToon(opts = {}) {
  const now = opts.now || (() => Date.now());
  const token = crypto.randomBytes(16).toString('hex');
  // echte antwoorden uit een Diagnose-download (Status > Diagnose > Download JSON) gaan voor de simulatie
  const FIX = new Map();
  const fkey = (path, q) => path + '?' + String(q || '').split('&').filter(kv => kv && !/^(from|to|tok|_)=/.test(kv)).sort().join('&');
  if (opts.fixtures) {
    try { const j = JSON.parse(require('fs').readFileSync(opts.fixtures, 'utf8'));
      (j.antwoorden || []).forEach(a => { if (a.ok && a.pad && a.pad.startsWith('/')) { const i = a.pad.indexOf('?'); FIX.set(fkey(i < 0 ? a.pad : a.pad.slice(0, i), i < 0 ? '' : a.pad.slice(i + 1)), a.tekst); } });
    } catch (e) { console.error('fixtures niet gelezen:', e.message); }
  }
  const S = {
    currentTemp: 1987, currentSetpoint: 1900, programState: 1, activeState: 1,
    burnerInfo: 0, modulation: 0, otCommError: 0, errorFound: 255, randomConfigId: 1804289383,
    states: { 0: 2050, 1: 1950, 2: 1500, 3: 1600, 4: 600 },
    statesSaved: '1',
    holidays: [],
    tempOffset: -0.5, preheat: 1, dhwEnabled: 1, dhwSetpoint: 60,
    ch: { heatingType: 3, maxHeaterTemp: 90, maxHeatingRate: 3 }, boilerType: 0,
    notifications: [], boost: null, ts: { installed: false, phase: '', t: 0, error: '', loggedIn: false, https: false },
    programUuid: '266d7c54-87ce-4139-95d1-e1b5d6b55ce7',
    statesUuid: '6c4f6f0e-2b0e-4b8a-9e3c-6f1b3d8a7c11',
    plugs: { 'dev_8': { uuid: 'a1b2c3d4-0000-0000-0000-00000000000a', name: 'KERSTBOOM', node: '8', on: 1, w: 42.5 },
             'dev_9': { uuid: 'a1b2c3d4-0000-0000-0000-00000000000b', name: 'Wasmachine', node: '9', on: 0, w: 0 } },
    elecNt: 7586961, elecLt: 7499868, gas: 9482591, prodNt: 1234567, prodLt: 765432,
    log: [], smokeAlarm: opts.smokeAlarm || '', smokeBat: opts.smokeBat, pressure: opts.pressure ?? 1.6
  };
  // standaard weekprogramma: [dag, uur, min, stand]
  const base = [];
  for (let d = 0; d < 7; d++) {
    const wk = d >= 1 && d <= 5;
    base.push([d, wk ? 6 : 8, wk ? 30 : 0, 1], [d, 8, 30, wk ? 3 : 1], [d, 17, 0, 0], [d, 23, 0, 2]);
  }
  // weekend: 08:00 thuis, 08:30 thuis (dubbel) weghalen
  S.program = base.filter((p, i, a) => !(i > 0 && a[i - 1][0] === p[0] && a[i - 1][3] === p[3]))
    .map(([d, h, m, s]) => ({ d, h, m, s }));

  function programJson() {
    const P = S.program.slice().sort((a, b) => (a.d * 1440 + a.h * 60 + a.m) - (b.d * 1440 + b.h * 60 + b.m));
    const entry = P.map((p, i) => {
      const n = P[(i + 1) % P.length];
      return { type: ['weekly_recurring'], startMin: [String(p.m)], startHour: [String(p.h)], startDayOfWeek: [String(p.d)],
        targetState: [String(p.s)], endMin: [String(n.m)], endHour: [String(n.h)], endDayOfWeek: [String(n.d)] };
    });
    S.holidays.forEach(h => entry.push({ type: ['holiday'], startTimeT: [String(h.startTimeT)], endTimeT: [String(h.endTimeT)],
      targetState: ['4'], entryId: [h.entryId] }));
    return { package: ['happ_thermstat'], uuid: [S.programUuid], type: ['program'], internalAddress: ['thermostatProgram'],
      visibility: ['1'], schedule: [{ entry }] };
  }
  function statesJson() {
    return { package: ['happ_thermstat'], uuid: [S.statesUuid], type: ['states'], internalAddress: ['thermostatStates'],
      visibility: ['1'], statesSaved: [S.statesSaved],
      states: [{ state: [0, 1, 2, 3, 4, 5].map(id => ({ id: [String(id)], tempValue: [String(S.states[id] ?? 600)], dhw: ['1'] })) }] };
  }
  // huidige stand volgens het programma
  function progNow() {
    const d = new Date(now()), wm = d.getDay() * 1440 + d.getHours() * 60 + d.getMinutes();
    const P = S.program.map(p => ({ t: p.d * 1440 + p.h * 60 + p.m, s: p.s })).sort((a, b) => a.t - b.t);
    let cur = P[P.length - 1], next = P[0];
    for (let i = 0; i < P.length; i++) if (P[i].t <= wm) { cur = P[i]; next = P[(i + 1) % P.length]; }
    let dt = next.t - wm; if (dt <= 0) dt += 10080;
    return { cur, next, nextTime: Math.floor(now() / 1000 / 60) * 60 + dt * 60 };
  }
  function holidayActive() {
    const t = now() / 1000;
    return S.holidays.find(h => t >= h.startTimeT && t < h.endTimeT);
  }
  function info() {
    const pn = progNow(), hol = holidayActive();
    let ps = S.programState, as = S.activeState, sp = S.currentSetpoint;
    if (hol) { ps = 4; as = 4; sp = S.states[4]; }
    else if (ps === 1) { as = pn.cur.s; sp = S.states[as]; }
    S.burnerInfo = S.currentTemp < sp - 20 ? 1 : 0; S.modulation = S.burnerInfo ? 35 : 0;
    const v = { currentTemp: S.currentTemp, currentSetpoint: sp, currentInternalBoilerSetpoint: S.burnerInfo ? 48 : 6,
      programState: ps, activeState: as, nextProgram: ps === 0 ? 0 : 1, nextState: hol ? -1 : pn.next.s,
      nextTime: hol ? hol.endTimeT : pn.nextTime, nextSetpoint: hol ? 0 : S.states[pn.next.s], randomConfigId: S.randomConfigId,
      errorFound: S.errorFound, connection: 0, burnerInfo: S.burnerInfo, otCommError: S.otCommError,
      currentModulationLevel: S.modulation, haveOTBoiler: 1 };
    const r = { result: 'ok' }; for (const k in v) r[k] = String(v[k]); return r;
  }
  const bump = () => { S.randomConfigId = (S.randomConfigId * 1103515245 + 12345) % 2147483647; };

  // eenvoudige XML-lezer voor setObjectConfig (alleen wat de Toon zelf schrijft)
  function parseConfigXml(xml) {
    if (!/^\s*<Config>/.test(xml)) return { ok: true, applied: false };            // Toon: "ok" maar doet niets
    const dev = (xml.match(/<device>([\s\S]*)<\/device>/) || [])[1] || '';
    const tag = (s, t) => (s.match(new RegExp('<' + t + '>([^<]*)</' + t + '>')) || [])[1];
    const addr = tag(dev, 'internalAddress'), uuid = tag(dev, 'uuid');
    if (addr === 'thermostatProgram') {
      if (uuid !== S.programUuid) return { ok: true, applied: false };              // zonder juiste uuid: niets
      const entries = [...dev.matchAll(/<entry type="weekly_recurring">([\s\S]*?)<\/entry>/g)].map(m => m[1]);
      if (!entries.length) return { ok: true, applied: false };
      S.program = entries.map(e => ({ d: +tag(e, 'startDayOfWeek'), h: +tag(e, 'startHour'), m: +tag(e, 'startMin'), s: +tag(e, 'targetState') }));
      bump(); return { ok: true, applied: true };
    }
    if (addr === 'thermostatStates') {
      if (uuid !== S.statesUuid) return { ok: true, applied: false };
      [...dev.matchAll(/<state>([\s\S]*?)<\/state>/g)].forEach(m => { S.states[+tag(m[1], 'id')] = +tag(m[1], 'tempValue'); });
      S.statesSaved = tag(dev, 'statesSaved') ?? S.statesSaved;   // veld niet meegestuurd = weg (zoals de echte Toon)
      bump(); return { ok: true, applied: true };
    }
    return { ok: true, applied: false };
  }

  function rrd(q) {
    const logger = q.loggerName, rra = q.rra || '5yrhours';
    const step = { '5min': 300, '5minweek': 300, '30days': 60, '5yrhours': 3600, '10yrhours': 3600, '10yrdays': 86400, '1yrdays': 86400 }[rra];
    const known = ['elec_quantity_nt', 'elec_quantity_lt', 'elec_quantity_nt_produ', 'elec_quantity_lt_produ', 'gas_quantity',
      'elec_flow', 'gas_flow', 'elec_produ_flow', 'elec_solar_flow', 'elec_solar_quantity', 'water_quantity', 'water_flow',
      'thermstat_realTemps', 'thermstat_setpoint', 'thermstat_boilerTemp', 'thermstat_boilerRetTemp', 'thermstat_boilerSetpoint',
      'thermstat_boilerChPressure', 'boiler_burner_minutes', 'elec_quantity_nt_orig', 'elec_quantity_lt_orig', 'gas_delivered', 'thermstat_boilerBurnerHours'];
    if (!known.includes(logger)) return { result: 'error', error: 'unknown logger' };
    if (!step) return { result: 'error', error: 'unknown rra' };
    const end = parseT(q.to, now()), start = parseT(q.from, end - step * 1000 * 48);
    const out = {}; let t0 = Math.ceil(start / 1000 / step) * step;
    // teller die per uur gemiddeld perH oploopt, met een dagritme; eindigt nu op de meterstand
    const cum = (ts, perH) => { const h = ts / 3600; return perH * h + perH * 0.6 * 24 / (2 * Math.PI) * Math.sin(h / 24 * 2 * Math.PI); };
    const nowS = now() / 1000, hourly = (ts, perH) => Math.round(cum(ts, perH) - cum(nowS, perH));
    const val = ts => {
      const h = new Date(ts * 1000).getHours();
      switch (logger) {
        case 'elec_quantity_nt': return S.elecNt + hourly(ts, 350);
        case 'elec_quantity_lt': return S.elecLt + hourly(ts, 150);
        case 'elec_quantity_nt_orig': return S.elecNt + hourly(ts, 300);
        case 'elec_quantity_lt_orig': return S.elecLt + hourly(ts, 130);
        case 'gas_delivered': return 1000 + hourly(ts, 60) + 1e6;
        case 'thermstat_boilerBurnerHours': return 4321;
        case 'elec_quantity_nt_produ': return S.prodNt + hourly(ts, 120);
        case 'elec_quantity_lt_produ': return S.prodLt + hourly(ts, 20);
        case 'gas_quantity': return S.gas + hourly(ts, 60);
        case 'elec_solar_quantity': return 2000000 + hourly(ts, 140);
        case 'water_quantity': return 512000 + hourly(ts, 12);
        case 'elec_flow': return 300 + Math.round(200 * Math.abs(Math.sin(ts / 3000)));
        case 'gas_flow': return h >= 6 && h < 22 ? 120 : 0;
        case 'elec_produ_flow': return h >= 9 && h < 17 ? 400 : 0;
        case 'elec_solar_flow': return h >= 8 && h < 18 ? Math.round(1500 * Math.sin((h - 8) / 10 * Math.PI)) : 0;
        case 'water_flow': return 0;
        case 'thermstat_realTemps': return +(19 + Math.sin(ts / 7200)).toFixed(2);
        case 'thermstat_setpoint': return S.currentSetpoint / 100;
        case 'thermstat_boilerTemp': return 45.2;
        case 'thermstat_boilerRetTemp': return 38.7;
        case 'thermstat_boilerSetpoint': return 48;
        case 'thermstat_boilerChPressure': return S.pressure;
        case 'boiler_burner_minutes': return 120000 + Math.floor(ts / 3600) % 100000;
      }
    };
    let n = 0;
    for (let t = t0; t * 1000 <= end && n < 5000; t += step, n++) {
      const k = q.readableTime === '1' ? rdt(new Date(t * 1000)) : String(t);
      out[k] = val(t);
    }
    if (q.samples && +q.samples > 0) { const ks = Object.keys(out); const keep = ks.slice(-(+q.samples)); for (const k of ks) if (!keep.includes(k)) delete out[k]; }
    return out;
  }

  function zwave() {
    const o = {
      dev_settings_device: { uuid: 'f00df00d-0000-0000-0000-000000000001', name: 'settings', type: 'dev_settings_device' },
      dev_4: { uuid: 'b0b0b0b0-0000-0000-0000-000000000004', name: 'HAE_METER_v4', type: 'HAE_METER_v4', IsConnected: '1', internalAddress: '4', HealthValue: '10' },
      'dev_4.1': { uuid: 'b0b0b0b0-0000-0000-0000-000000000041', name: 'HAE_METER_v4_1', type: 'gas', CurrentGasFlow: '120.00', CurrentGasQuantity: String(S.gas), internalAddress: '4.1' },
      'dev_4.4': { uuid: 'b0b0b0b0-0000-0000-0000-000000000044', name: 'HAE_METER_v4_4', type: 'elec_delivered_nt', CurrentElectricityFlow: '410.00', CurrentElectricityQuantity: String(S.elecNt), internalAddress: '4.4' },
      'dev_4.5': { uuid: 'b0b0b0b0-0000-0000-0000-000000000045', name: 'HAE_METER_v4_5', type: 'elec_received_nt', CurrentElectricityFlow: '0.00', CurrentElectricityQuantity: String(S.prodNt), internalAddress: '4.5' },
      'dev_4.6': { uuid: 'b0b0b0b0-0000-0000-0000-000000000046', name: 'HAE_METER_v4_6', type: 'elec_delivered_lt', CurrentElectricityFlow: '0.00', CurrentElectricityQuantity: String(S.elecLt), internalAddress: '4.6' },
      'dev_4.7': { uuid: 'b0b0b0b0-0000-0000-0000-000000000047', name: 'HAE_METER_v4_7', type: 'elec_received_lt', CurrentElectricityFlow: '0.00', CurrentElectricityQuantity: String(S.prodLt), internalAddress: '4.7' },
      dev_12: { uuid: 'c0c0c0c0-0000-0000-0000-000000000012', name: 'Rookmelder gang', type: 'FGSD002', IsConnected: '1', CurrentBatteryLevel: String(S.smokeBat ?? 87), CurrentTemperature: '20.5', TamperingDetected: '0', AlarmStatus: S.smokeAlarm || 'clear', internalAddress: '12' }
    };
    for (const k in S.plugs) {
      const p = S.plugs[k];
      o[k] = { uuid: p.uuid, name: p.name, type: 'NAS_WR01ZE', IsConnected: '1', internalAddress: p.node,
        TargetStatus: String(p.on), CurrentState: String(p.on), CurrentElectricityFlow: (p.on ? p.w : 0).toFixed(2),
        CurrentElectricityQuantity: '68260', HealthValue: '10' };
    }
    return o;
  }
  const findPlug = q => Object.values(S.plugs).find(p => (q.uuid && p.uuid === q.uuid) || (q.nodeID && p.node === String(q.nodeID)));

  const OK = { result: 'ok' };
  const handlers = {
    happ_thermstat: {
      getThermostatInfo: () => info(),
      setSetpoint: q => { const v = Math.round(+q.Setpoint); if (!isFinite(v)) return { result: 'error', error: 'invalid setpoint' };
        S.currentSetpoint = Math.max(600, Math.min(3000, v)); S.activeState = -1; if (S.programState === 1) S.programState = 2; return OK; },
      roomSetpoint: q => handlers.happ_thermstat.setSetpoint(q),
      changeSchemeState: q => {
        const st = +q.state, ts = q.temperatureState != null ? +q.temperatureState : null;
        if (isNaN(st)) return { result: 'error', error: 'missing state' };
        if (st === 0) { S.programState = 0; if (ts != null) { S.activeState = ts; S.currentSetpoint = S.states[ts]; } }
        else if (st === 1) { S.programState = 1; S.holidays = S.holidays.filter(h => !holidayActive() || h !== holidayActive()); }
        else if (st === 2 || st === 8) { if (ts != null) { S.activeState = ts; S.currentSetpoint = S.states[ts]; } if (S.programState !== 0) S.programState = st; }
        else S.programState = st;
        return OK;
      },
      getStateValue: q => S.states[+q.stateId] == null ? { result: 'error', error: 'invalid state' } : { result: 'ok', stateValue: String(S.states[+q.stateId]) },
      updateStateValue: q => { const id = +q.stateId, v = Math.round(+q.newValue);
        if (!(id >= 0 && id <= 5) || !(v >= 500 && v <= 3000)) return { result: 'error', error: 'invalid value' };
        S.states[id] = v; bump(); return OK; },
      GetHolidays: () => ({ result: 'ok', entry: S.holidays.map(h => ({ startTimeT: String(h.startTimeT), endTimeT: String(h.endTimeT), entryId: h.entryId })) }),
      SetHoliday: q => { const a = +q.startTimeT, b = +q.endTimeT, sp = Math.round(+q.setpoint);
        if (!(a > 0 && b > a)) return { result: 'error', error: 'invalid period' };
        if (sp >= 500 && sp <= 3000) S.states[4] = sp;
        const id = q.entryId || crypto.randomUUID();
        S.holidays = S.holidays.filter(h => h.entryId !== id).concat([{ startTimeT: a, endTimeT: b, entryId: id }]).slice(-1);
        bump(); return OK; },
      RemoveHoliday: q => { S.holidays = S.holidays.filter(h => h.entryId !== q.entryId); bump(); return OK; }
    },
    hcb_config: {
      getLocale: () => ({ result: 'ok', locale: 'nl_NL', timezone: 'Europe/Amsterdam' }),
      getObjectConfigTree: q => {
        if (q.package !== 'happ_thermstat') return { result: 'error', error: 'unknown package' };
        if (q.internalAddress === 'thermostatProgram') return programJson();
        if (q.internalAddress === 'thermostatStates') return statesJson();
        return { result: 'error', error: 'unknown object' };
      },
      setObjectConfig: q => {
        if (q.config == null) return { result: 'error', error: 'No config in message!' };
        parseConfigXml(q.config); return OK;
      }
    },
    happ_pwrusage: {
      GetCurrentUsage: () => {
        const f = 350 + Math.round(150 * Math.sin(now() / 60000));
        return { result: 'ok',
          powerUsage: { value: f, dayCost: 1.23, valueProduced: 0, dayCostProduced: 0, avgValue: 402.5, meterReading: S.elecNt, meterReadingLow: S.elecLt,
            dayUsage: 5421, dayLowUsage: 2100, isSmart: 1 },
          powerProduction: { value: 0, dayCost: 0, avgValue: 0, meterReading: S.prodNt, meterReadingLow: S.prodLt, dayUsage: 0, dayLowUsage: 0 },
          gasUsage: { value: 120, dayCost: 2.1, avgValue: 98.1, meterReading: S.gas, dayUsage: 2310, isSmart: 1 } };
      }
    },
    hdrv_zwave: {
      'getDevices.json': () => zwave(),
      basicCommand: q => { const p = findPlug(q); if (!p) return { result: 'error', error: 'no such device' }; p.on = +q.state ? 1 : 0; return OK; },
      GetBasic: q => findPlug(q) ? OK : { result: 'error', error: 'no such device' }
    },
    hcb_rrd: { getRrdData: q => rrd(q) }
  };

  // app-diensten op poort 8099 (cgi-bin/bxt, cgi-bin/ts, cgi-bin/update): dezelfde regels als de shellscripts
  function bxt(q) {
    const r = (out) => ({ ok: true, op: q.op, out });
    switch (q.op) {
      case 'GetTempOffset': return r(`<offset>${S.tempOffset.toFixed(1)}</offset><measuredTemp>${S.currentTemp - Math.round(S.tempOffset * 100)}</measuredTemp>`);
      case 'GetDataSet':
        if (q.name === 'thermostatInfo') return r(`<thermostatInfo><currentTemp>${S.currentTemp}</currentTemp><errorFound>255</errorFound><hasBoilerFault>0</hasBoilerFault><boilerModuleConnected>1</boilerModuleConnected><haveOTBoiler>1</haveOTBoiler><preheating>0</preheating></thermostatInfo>`);
        if (q.name === 'billingInfo') return r('<billingInfo><info><type>elec</type><price>0.2914</price><lowPrice>0.2714</lowPrice><rate>1</rate></info><info><type>gas</type><price>1.4102</price></info></billingInfo>');
        return { ok: false, error: 'dataset niet toegestaan' };
      case 'AdjustTempOffset': if (!/^-?\d(\.\d)?$/.test(q.offset || '') || Math.abs(+q.offset) > 6) return { ok: false, error: 'offset ongeldig' }; S.tempOffset = +q.offset; return r('<result>ok</result>');
      case 'SetPreheating': if (!['0', '1'].includes(q.enable)) return { ok: false, error: 'enable moet 0 of 1 zijn' }; S.preheat = +q.enable; return r('<result>ok</result>');
      case 'GetDhwSettings': return r(`<dhwEnabled>${S.dhwEnabled}</dhwEnabled><dhwSetpoint>${S.dhwSetpoint}</dhwSetpoint><dhwMinSetpoint>40</dhwMinSetpoint><dhwMaxSetpoint>65</dhwMaxSetpoint>`);
      case 'SetDhwSettings': if (q.dhwSetpoint != null && !(+q.dhwSetpoint >= 30 && +q.dhwSetpoint <= 65)) return { ok: false, error: 'dhwSetpoint 30..65' };
        if (q.dhwEnabled != null) S.dhwEnabled = +q.dhwEnabled; if (q.dhwSetpoint != null) S.dhwSetpoint = +q.dhwSetpoint; return r('<result>ok</result>');
      case 'GetChSettings': return r(`<heatingType>${S.ch.heatingType}</heatingType><maxHeaterTemp>${S.ch.maxHeaterTemp}</maxHeaterTemp><maxHeatingRate>${S.ch.maxHeatingRate}</maxHeatingRate>`);
      case 'SetChSettings': if (!['0', '3'].includes(q.heatingType)) return { ok: false, error: 'heatingType 0 of 3' };
        ['heatingType', 'maxHeaterTemp', 'maxHeatingRate'].forEach(k => { if (q[k] != null) S.ch[k] = +q[k]; }); return r('<result>ok</result>');
      case 'GetBoilerType': return r(`<ot>${S.boilerType}</ot>`);
      case 'GetKetel': return { ok: true, op: q.op, ...Object.fromEntries(['GetTempOffset', 'GetDhwSettings', 'GetChSettings', 'GetBoilerType'].map(op => [op, bxt({ op }).out])) };
      case 'Notify': if (!q.text) return { ok: false, error: 'tekst leeg' }; S.notifications.push(q.text); return r('');
      case 'ping': return r('pong');
      case 'Boost': { const d = +(q.delta || 100), m = +(q.min || 60); if (!(d >= 50 && d <= 300) || !(m >= 15 && m <= 240)) return { ok: false, error: 'ongeldig' };
        const prev = S.boost ? S.boost.prev : +info().currentSetpoint, tgt = Math.min(3000, prev + d);
        S.boost = { end: Math.floor(now() / 1000) + m * 60, target: tgt, prev, ps: S.programState, as: S.activeState };
        handlers.happ_thermstat.setSetpoint({ Setpoint: tgt }); return { ok: true, op: 'Boost', end: S.boost.end, target: tgt }; }
      case 'BoostStatus': return S.boost ? { ok: true, op: 'BoostStatus', active: true, end: S.boost.end, target: S.boost.target, previous: S.boost.prev } : { ok: true, op: 'BoostStatus', active: false };
      case 'BoostStop': if (S.boost) { const b = S.boost; S.boost = null; if (b.ps === 1 || b.ps === 2) { S.programState = 1; } else handlers.happ_thermstat.setSetpoint({ Setpoint: b.prev }); } return { ok: true, op: 'BoostStop' };
      default: return { ok: false, error: 'op niet toegestaan' };
    }
  }
  // Tailscale-installatie in de tijd nagespeeld: installeren (6 s), inloggen (na 8 s vanzelf), HTTPS-toestemming (6 s), klaar
  function tsState() {
    const t = S.ts, el = (now() - t.t) / 1000;
    if (t.phase && ['controleren', 'downloaden', 'controleren-download', 'uitpakken', 'testen', 'starten'].includes(t.phase)) {
      const ph = ['controleren', 'downloaden', 'downloaden', 'controleren-download', 'uitpakken', 'testen', 'starten'];
      if (el >= 7) { t.installed = true; t.phase = 'inloggen'; t.t = now(); } else t.phase = ph[Math.floor(el)];
    }
    if (t.phase === 'inloggen' && (now() - t.t) / 1000 >= 8) { t.loggedIn = true; t.phase = 'https-toestemming'; t.t = now(); }
    if (t.phase === 'https-toestemming' && (now() - t.t) / 1000 >= 6) { t.https = true; t.phase = 'klaar'; }
    const st = !t.installed ? null : { BackendState: t.loggedIn ? 'Running' : 'NeedsLogin', AuthURL: t.loggedIn ? '' : 'https://login.tailscale.com/a/mock123',
      Self: t.loggedIn ? { DNSName: 'toon.tail1234.ts.net.', TailscaleIPs: ['100.101.102.103'], KeyExpiry: new Date(now() + 179 * 864e5).toISOString() } : null };
    return { installed: t.installed, running: t.installed, phase: t.phase, error: t.error, enableUrl: t.phase === 'https-toestemming' ? 'https://login.tailscale.com/f/serve?node=mock' : '',
      version: t.installed ? '1.106.6' : '', target: '1.106.6', kernel: '4.9.88', arch: 'armv7l', memFreeMB: 410, diskFreeMB: 520,
      serve: t.https ? { TCP: { 443: { HTTPS: true } } } : null, status: st };
  }
  function tsCgi(q) {
    switch (q.op) {
      case 'sensors': return { ok: true, temperature: +(S.currentTemp / 100).toFixed(1), humidity: 51.3, tvoc: null, eco2: null, intensity: 60 };
      case 'info': return { ok: true, uz: true, model: 'toon2', firmware: '6.4.5', kernel: '4.9.88', arch: 'armv7l', memFreeMB: 410, diskFreeMB: 520, uptime: 86400 * 3, boilerstatusApp: true, cpuTemp: 52.4, load: 0.42, rssi: -58, monitor: true, tsc: true, lastBackup: '20261220 0300', appDir: '/mnt/data/toon-pwa/app', time: Math.floor(now() / 1000) };
      case 'status': return { ok: true, ts: tsState() };
      case 'install': if (['controleren', 'downloaden', 'uitpakken', 'testen', 'starten'].includes(S.ts.phase)) return { ok: false, error: 'installatie loopt al' };
        S.ts.phase = 'controleren'; S.ts.t = now(); S.ts.error = ''; return { ok: true, op: 'install', started: true };
      case 'up': case 'serve': return { ok: true, op: q.op, started: true };
      case 'relogin': Object.assign(S.ts, { loggedIn: false, https: false, phase: 'inloggen', t: now() }); return { ok: true, op: 'relogin', started: true };
      case 'remove': Object.assign(S.ts, { installed: false, loggedIn: false, https: false, phase: '' }); return { ok: true, op: 'remove', started: true };
      default: return { ok: false, error: 'op niet toegestaan' };
    }
  }

  // cgi-bin/app: ToonStore, meldingen, logboek (zelfde regels als public/cgi-app.sh)
  let REPO = '';
  try { REPO = require('fs').readFileSync(require('path').join(__dirname, 'test', 'ToonRepo.xml'), 'utf8'); } catch {
    REPO = '<repository><app><name>ToonStore</name><version>5.2.3</version><folder>toonstore</folder><description>App store</description><author>Toonz</author><firmwareminimum>5.00.0</firmwareminimum><firmwaremaximum>9.99.9</firmwaremaximum><toon2only>no</toon2only><allowdeletion>no</allowdeletion></app>' +
      '<app><name>Boilerstatus</name><version>2.0.4</version><folder>boilerstatus</folder><description>Ketelgegevens</description><author>TSC</author><firmwareminimum>5.00.0</firmwareminimum><firmwaremaximum>9.99.9</firmwaremaximum><toon2only>no</toon2only><allowdeletion>yes</allowdeletion></app></repository>';
  }
  S.apps = { toonstore: '5.2.3', boilerstatus: '1.0.0', toonopafstand: '1.0.0' }; S.appJob = null;
  S.notify = { url: '', LOW_TEMP: 800, DROP: 150, LOW_PRESSURE: '1.0', LOW_BATTERY: 20 }; S.notifyLog = [];
  const NK = ['SMOKE', 'PRESSURE', 'COLD', 'DROPN', 'BOILER', 'METER', 'WATER', 'WEEKLY', 'TS', 'PRICE', 'SLIM', 'THUIS', 'WACHT', 'VAK'];
  function appCgi(q) {
    if (S.appJob && now() - S.appJob.t > 8000) { S.appJob.i.forEach(p => { const m = p.match(/^(.*)-([0-9.]+)$/); S.apps[m[1]] = m[2]; }); S.appJob.d.forEach(f => delete S.apps[f]); S.appJob = null; }
    const fail = e => ({ ok: false, error: e });
    switch (q.op) {
      case 'apps': return { ok: true, tsc: true, busy: !!S.appJob, firmware: '6.4.5', nxt: true, apps: Object.entries(S.apps).map(([folder, version]) => ({ folder, version })) };
      case 'repo': return { ok: true, xml: REPO };
      case 'apply': {
        if (S.appJob) return fail('Er loopt al een installatie; probeer het over een minuut opnieuw');
        const I = (q.install || '').split(',').filter(Boolean), D = (q.remove || '').split(',').filter(Boolean);
        for (const p of I) if (!/^[A-Za-z0-9_]+-[0-9][0-9.]*$/.test(p)) return fail('ongeldige app: ' + p);
        for (const p of D) { if (!/^[A-Za-z0-9_]+$/.test(p)) return fail('ongeldige app: ' + p); if (p === 'toonstore') return fail('de ToonStore zelf kan niet worden verwijderd'); }
        if (I.length > 3) return fail('maximaal drie apps tegelijk (zoals de ToonStore)');
        if (!I.length && !D.length) return fail('niets te doen');
        S.appJob = { i: I, d: D, t: now() }; return { ok: true, op: 'apply', install: I.join(' '), remove: D.join(' ') };
      }
      case 'notify_get': { const r = { ok: true, ...S.notify }; NK.forEach(k => { r['NOTIFY_' + k] = S.notify['NOTIFY_' + k] ?? 1; }); return r; }
      case 'notify_set': {
        const u = q.url || '';
        if (u && !/^https?:\/\/[A-Za-z0-9.-]+(:[0-9]+)?\/[A-Za-z0-9_-]{6,64}$/.test(u)) return fail('Ongeldig adres; gebruik https://ntfy.sh/<topic> (letters, cijfers, - en _)');
        const n = (v, d, lo, hi) => { v = v === undefined || v === '' ? d : +v; return Number.isInteger(v) && v >= lo && v <= hi ? v : null; };
        const LT = n(q.LOW_TEMP, 800, 400, 1600), DR = n(q.DROP, 150, 50, 500), LB = n(q.LOW_BATTERY, 20, 5, 50), LP = q.LOW_PRESSURE || '1.0';
        if (LT === null) return fail('LOW_TEMP 400..1600'); if (DR === null) return fail('DROP 50..500'); if (!/^[0-2](\.[0-9])?$/.test(LP)) return fail('LOW_PRESSURE 0.5..2.0'); if (LB === null) return fail('LOW_BATTERY 5..50');
        S.notify = { url: u, LOW_TEMP: LT, DROP: DR, LOW_PRESSURE: LP, LOW_BATTERY: LB }; NK.forEach(k => { S.notify['NOTIFY_' + k] = q['NOTIFY_' + k] === '0' ? 0 : 1; });
        return { ok: true, op: 'notify_set' };
      }
      case 'notify_test': if (!S.notify.url) return fail('Eerst een meldingsadres instellen'); S.notifyLog.push(new Date(now()).toISOString().slice(0, 19).replace('T', ' ') + ' Toon op Afstand: Testbericht'); return { ok: true, op: 'notify_test' };
      case 'tarief_get': return { ok: true, set: !!S.tarief, p: S.tarief || [] };
      case 'tarief_set': { const p = ['n', 'l', 'g', 'rn', 'rl', 'v'].map(k => +(q[k] || '0').replace(',', '.')); if (p.some(v => !(v >= 0 && v <= 20))) return fail('Prijs moet tussen 0 en 20 euro liggen'); S.tarief = p; return { ok: true, op: 'tarief_set' }; }
      case 'verwijder': return q.zeker === 'ja' ? { ok: true, op: 'verwijder' } : fail('Niet bevestigd');
      case 'selftest': case 'selftest_laatste': return { ok: true, fouten: 0, waarschuwingen: 1, modus: 'json', versie: 'v3.7.0', tijd: Math.floor(now() / 1000), items: [
        { id: 'bestanden', niveau: 'kritiek', ok: true, tekst: 'Alle bestanden van de app aanwezig' }, { id: 'syntaxis', niveau: 'kritiek', ok: true, tekst: 'Alle scripts zijn geldig voor de sh van deze Toon' },
        { id: 'programmas', niveau: 'kritiek', ok: true, tekst: "Benodigde programma's aanwezig (curl, awk, sed, sha256sum, ...)" }, { id: 'functies', niveau: 'kritiek', ok: true, tekst: 'Hulpfuncties rekenen goed met de BusyBox van deze Toon' },
        { id: 'diensten', niveau: 'kritiek', ok: true, tekst: 'App-diensten op poort 8099 geven antwoord' }, { id: 'bewaking', niveau: 'waarschuwing', ok: true, tekst: 'Bewaking (toon-monitor) draait' },
        { id: 'klimaatlog', niveau: 'waarschuwing', ok: false, tekst: 'Klimaatlog bijgewerkt (de laatste 14 min geleden)' }, { id: 'busybox', niveau: 'info', ok: true, tekst: "BusyBox v1.27.2, zonder 'command' (de scripts gebruiken het niet)" },
        { id: 'vorige', niveau: 'info', ok: true, tekst: S.vorige ? 'Vorige versie ' + S.vorige + ' bewaard (terugzetten kan)' : 'Geen vorige versie bewaard' }] };
      case 'vorige': return { ok: true, nu: S.versie, vorige: S.vorige, rollback: S.rollback };
      case 'terugzetten': { if (q.zeker !== 'ja') return fail('Niet bevestigd'); if (!S.vorige) return fail('Er is geen vorige versie bewaard');
        const v = S.vorige; S.rollback = { van: S.versie, naar: v, tijd: Math.floor(now() / 1000), auto: false, reden: 'met de hand' }; S.vorige = S.versie; S.versie = v; return { ok: true, op: 'terugzetten', naar: v }; }
      case 'logs': return { ok: true, meldingen: S.notifyLog.join('\n'), tailscale: '', update: '2026-12-20 03:12 geen update (v3.3.0)', installatie: '', herstel: 'herstel klaar', toonstore: '' };
      default: return fail('op niet toegestaan');
    }
  }

  // cgi-bin/klimaat: stooklijn en slim voorverwarmen (zelfde regels als public/cgi-klimaat.sh).
  // MOCK_OT=0: een aan/uit-ketel (geen OpenTherm), dan weigert de stooklijn.
  S.versie = 'v3.7.0'; S.vorige = 'v3.6.0'; S.rollback = null;
  S.kl = { lat: null, lon: null, stook: 0, max: 60, voet: 30, koud: 60, vv: 0, vvmax: 120, orig: null, log: [] };
  const KOT = process.env.MOCK_OT !== '0';
  function klimaatCgi(q) {
    const K = S.kl, fail = e => ({ ok: false, error: e }), t = Math.floor(now() / 1000), int = (v, a, b) => /^\d+$/.test(v) && +v >= a && +v <= b;
    const doel = b => Math.round(Math.min(K.max, Math.min(K.koud, Math.max(K.voet, K.voet + (K.koud - K.voet) * (20 - b) / 30))));
    const bt = () => (K.lat != null ? 6.8 : null), ot = KOT ? { ok: true, reden: 'De Toon praat via OpenTherm met de ketel', module: 1, otketel: 1, fout: 0, tabel: 6 } : { ok: false, reden: 'De Toon ziet geen OpenTherm-ketel (de ketel hangt aan de aan/uit-aansluiting)', module: 1, otketel: 0, fout: 0, tabel: 0 };
    const uit = () => {
      const buiten = bt();
      const st = !K.stook ? { staat: 'uit', tekst: 'De stooklijn staat uit' } : !KOT ? { staat: 'gepauzeerd', tekst: ot.reden } : buiten == null ? { staat: 'actief', tekst: 'geen buitentemperatuur (locatie niet ingesteld): de ingestelde maximale aanvoer', doel: K.max, nu: K.max } : { staat: 'actief', tekst: 'buiten ' + buiten + ' graden (Open-Meteo)', buiten, doel: doel(buiten), nu: doel(buiten) };
      const vv = !K.vv ? { staat: 'uit', tekst: 'Slim voorverwarmen staat uit' } : { staat: 'gepland', tekst: 'Begint om 06:12 met opwarmen naar 20,0 graden voor 06:45', start: t + 3600, om: t + 5580, doel: 2000, minuten: 33 };
      return { ok: true, lat: K.lat, lon: K.lon, stook: K.stook, max: K.max, voet: K.voet, koud: K.koud, vv: K.vv, vvmax: K.vvmax, ot, buiten, bron: buiten == null ? '' : 'weer',
        verwachting: buiten == null ? [] : [0, 1, 2, 3, 4, 5].map(i => [t - t % 3600 + i * 3600, +(6.6 + Math.sin(i) * 0.8).toFixed(1)]), orig: K.orig,
        stookstatus: { ...st, tijd: t }, vvstatus: { ...vv, tijd: t }, snelheid: 140, snelheidbron: 'geleerd', vensters: 5, log: K.log.slice(-25).join('\n') };
    };
    switch (q.op) {
      case 'get': case 'ot': return uit();
      case 'set': {
        let la = q.lat, lo = q.lon;
        if (la || lo) { if (!/^-?\d{1,2}(\.\d{1,6})?$/.test(la) || Math.abs(+la) > 90) return fail('Breedtegraad ongeldig'); if (!/^-?\d{1,3}(\.\d{1,6})?$/.test(lo) || Math.abs(+lo) > 180) return fail('Lengtegraad ongeldig'); }
        const v = { stook: q.stook ?? String(K.stook), max: q.max ?? String(K.max), voet: q.voet ?? String(K.voet), koud: q.koud ?? String(K.koud), vv: q.vv ?? String(K.vv), vvmax: q.vvmax ?? String(K.vvmax) };
        if (!['0', '1'].includes(v.stook) || !['0', '1'].includes(v.vv)) return fail('aan/uit moet 0 of 1 zijn');
        if (!int(v.max, 30, 90)) return fail('Maximale aanvoer moet tussen 30 en 90 graden liggen');
        if (!int(v.voet, 20, 50)) return fail('Aanvoer bij 20 graden buiten moet tussen 20 en 50 graden liggen');
        if (!int(v.koud, 30, 90)) return fail('Aanvoer bij -10 graden buiten moet tussen 30 en 90 graden liggen');
        if (+v.voet > +v.koud) return fail('De aanvoer bij -10 graden moet minstens zo hoog zijn als bij 20 graden');
        if (+v.voet > +v.max) return fail('De maximale aanvoer moet minstens zo hoog zijn als de aanvoer bij 20 graden');
        if (!int(v.vvmax, 15, 240)) return fail('Maximaal eerder beginnen: 15 tot 240 minuten');
        if (v.stook === '1' && !K.stook && !KOT) return fail('De stooklijn kan alleen aan als de Toon via OpenTherm met de ketel praat. Nu: ' + ot.reden + '.');
        if (la) { K.lat = +(+la).toFixed(2); K.lon = +(+lo).toFixed(2); }
        const was = K.stook; Object.assign(K, { stook: +v.stook, max: +v.max, voet: +v.voet, koud: +v.koud, vv: +v.vv, vvmax: +v.vvmax });
        const d = new Date(now()).toISOString().slice(0, 19).replace('T', ' ');
        if (K.stook && !was) { K.orig = S.ch.maxHeaterTemp; K.log.push(d + ' stooklijn aan; oorspronkelijke maximale aanvoer ' + K.orig + ' graden bewaard'); }
        if (K.stook) { const b = bt(), n = b == null ? K.max : doel(b); if (n !== S.ch.maxHeaterTemp) { K.log.push(d + ' stooklijn: maximale aanvoer ' + S.ch.maxHeaterTemp + ' -> ' + n + ' graden'); S.ch.maxHeaterTemp = n; } }
        if (!K.stook && was && K.orig != null) { S.ch.maxHeaterTemp = K.orig; K.log.push(d + ' stooklijn: maximale aanvoer teruggezet op ' + K.orig + ' graden (stooklijn uitgezet)'); K.orig = null; }
        return uit();
      }
      default: return fail('op niet toegestaan');
    }
  }

  // cgi-bin/hw: HomeWizard P1-meter (zelfde regels als public/cgi-hw.sh). Waarden wijken bewust af van de
  // meetadapter (factor 1,3 en 777 W), zodat in de app te zien is welke bron gebruikt wordt.
  S.hw = { on: false, ip: '' }; S.hwDevs = []; S.hwFirst = 0; S.hwInj = false;
  const HWALL = { '192.168.1.51': { type: 'HWE-SKT', w: 45.6, on: true, lock: false }, '192.168.1.52': { type: 'HWE-SKT', w: 90, on: true, lock: true }, '192.168.1.60': { type: 'HWE-WTR', m3: 123.456, lpm: 0 } };
  function hwCgi(q) {
    const fail = e => ({ ok: false, error: e });
    switch (q.op) {
      case 'get': return { ok: true, on: S.hw.on, ip: S.hw.ip, inject: S.hwInj, nxt: true, water: S.hwDevs.some(d => d.type === 'HWE-WTR'), first: S.hwFirst, history: S.hwFirst ? 4000 : S.hw.on ? 12 : 0 };
      case 'set': {
        const on = q.on, ip = q.ip || '';
        if (on !== '0' && on !== '1') return fail('on moet 0 of 1 zijn');
        if (ip && !/^[A-Za-z0-9][A-Za-z0-9.-]{0,62}(:[0-9]{1,5})?$/.test(ip)) return fail('Ongeldig adres');
        if (on === '1') { if (!ip) return fail('Vul het adres van de P1-meter in of tik op Zoeken'); if (ip !== '192.168.1.50') return fail('Geen antwoord van ' + ip + '. Klopt het adres en staat de P1-meter aan?'); }
        S.hw = { on: on === '1', ip }; return { ok: true, on: S.hw.on, ip };
      }
      case 'scan': return { ok: true, net: '192.168.1.0/24', found: [{ ip: '192.168.1.50', type: 'HWE-P1', serial: '5c2fafabcdef', firmware: '6.0204' }], devices: Object.keys(HWALL).map(ip => ({ ip, type: HWALL[ip].type, serial: 'aa', firmware: '4.07' })) };
      case 'import': if (!S.hw.on) return fail('Zet eerst HomeWizard aan'); if (S.hwFirst) return fail('Geen oudere gegevens gevonden om over te nemen'); S.hwFirst = Math.floor(now() / 1000) - 3000 * 86400; return { ok: true, rows: 3840 };
      case 'inject': if (q.on === '1' && !S.hw.on) return fail('Zet eerst HomeWizard aan'); S.hwInj = q.on === '1'; return { ok: true, inject: S.hwInj };
      case 'devs': return { ok: true, devs: S.hwDevs.map(d => { const a = HWALL[d.ip]; return { ip: d.ip, type: a.type, name: d.name, ok: true, on: !!a.on, lock: !!a.lock, w: a.type === 'HWE-SKT' ? (a.on ? a.w : 0) : null, kwh: 1.2, m3: a.m3 ?? null, lpm: a.lpm ?? null }; }) };
      case 'dev_add': { const a = HWALL[q.ip]; if (!a) return fail('Geen antwoord van ' + q.ip); S.hwDevs = S.hwDevs.filter(d => d.ip !== q.ip).concat({ ip: q.ip, type: a.type, name: q.name || (a.type === 'HWE-WTR' ? 'Watermeter' : 'Socket') }); return { ok: true, type: a.type }; }
      case 'dev_del': S.hwDevs = S.hwDevs.filter(d => d.ip !== q.ip); return { ok: true };
      case 'switch': { const a = HWALL[q.ip]; if (!a || !S.hwDevs.some(d => d.ip === q.ip)) return fail('Onbekende socket'); if (a.lock && q.on === '0') return fail('De socket nam het niet aan (vergrendeld of niet bereikbaar)'); a.on = q.on === '1'; return { ok: true, on: a.on }; }
      case 'usage': {
        if (!S.hw.on) return fail('HomeWizard staat uit');
        return { ok: true, result: 'ok', source: 'homewizard', time: Math.floor(now() / 1000),
          powerUsage: { value: 777, avgValue: 512.3, meterReading: Math.round(S.elecNt * 1.3), meterReadingLow: Math.round(S.elecLt * 1.3), dayUsage: 7777, dayLowUsage: 3000, isSmart: 1 },
          powerProduction: { value: 0, avgValue: 0, meterReading: 0, meterReadingLow: 0, dayUsage: 0, dayLowUsage: 0 },
          gasUsage: { value: 90, meterReading: Math.round(S.gas * 1.3), dayUsage: 3333, isSmart: 1 } };
      }
      case 'rrd': {
        const l = q.loggerName || '';
        if (/^water_/.test(l)) { const r = rrd(q), d = {}; for (const k in r) if (typeof r[k] === 'number') d[k] = r[k]; return { ok: true, data: d }; }
        if (!S.hw.on) return fail('HomeWizard staat uit');
        if (!/^(elec_quantity_(nt|lt)(_produ)?|gas_quantity|elec_produ_flow|elec_flow|elec_power)$/.test(l)) return { ok: true, data: {} };
        const r = rrd(q), d = {};
        for (const k in r) if (typeof r[k] === 'number') d[k] = /flow/.test(l) ? r[k] : Math.round(r[k] * 1.3);
        return { ok: true, data: d };
      }
      default: return fail('op niet toegestaan');
    }
  }

  // cgi-bin/slim: uurprijzen en slim schakelen (zelfde regels als public/cgi-slim.sh). Prijzen: vast dagpatroon.
  S.prijs = { on: false, opslag: 0, eb: '', aftrek: 0, btw: 0, limiet: 0.2, dag: 0, gopslag: 0, geb: '', vast: 0 }; S.regels = []; S.slimLog = [];
  const DAG = [.10, .09, .08, .07, .075, .09, .12, .20, .22, .18, .10, .04, -.01, -.02, .03, .09, .16, .25, .30, .26, .19, .15, .13, .11];
  const lhour = t => new Date(t * 1000).getHours(), mprijs = t => +(DAG[lhour(t)] + (Math.floor(t / 86400) % 5) * .01).toFixed(5);
  function slimCgi(q) {
    const fail = e => ({ ok: false, error: e }), nu = Math.floor(now() / 1000);
    const midn = new Date(now()); midn.setHours(0, 0, 0, 0); const m0 = midn / 1000, laatste = m0 + (new Date(now()).getHours() >= 14 ? 172800 : 86400);
    const nr = (v, lo, hi, d) => { v = v === undefined || v === '' ? d : +String(v).replace(',', '.'); return v === '' || (v >= lo && v <= hi) ? v : null; };
    const plan = r => { const f = Math.floor(r.van / 100) % 24, g = Math.ceil(r.tot / 100) % 24; let s = nu - nu % 3600; const inw = h => f === g || (f < g ? h >= f && h < g : h >= f || h < g);
      if (!inw(lhour(s))) while (lhour(s) !== f) s += 3600; while (lhour(s) !== f) s -= 3600; const U = [s]; for (let t = s + 3600; lhour(t) !== g && U.length < 25; t += 3600) U.push(t);
      const P = U.filter(t => t < laatste); if (r.soort === 'onder') return P.filter(t => mprijs(t) * 1.21 + S.prijs.opslag + .11 <= r.p1);
      if (r.soort === 'goedkoop') return [...P].sort((a, b) => mprijs(a) - mprijs(b)).slice(0, r.p1).sort(); let b = null;
      for (let i = 0; i + r.p1 <= P.length; i++) { const x = P.slice(i, i + r.p1), v = x.reduce((a, t) => a + mprijs(t), 0); if (!b || v < b.v - 1e-9) b = { v, x }; } return b ? b.x : []; };
    switch (q.op) {
      case 'prijs_get': { const van = +(q.van || nu - 172800), uur = {}, gas = {}, P = S.prijs;
        if (P.on) { for (let t = Math.max(m0 - 35 * 86400, van - van % 3600); t < laatste; t += 3600) uur[t] = mprijs(t); gas[m0 - 64800] = .69; gas[m0 + 21600] = .66; }
        return { ok: true, ...P, ebjaar: { 2025: .12286, 2026: .11085, 2027: .1065 }, gebjaar: { 2025: .69957, 2026: .7268, 2027: .7457 }, tijd: P.on ? nu - 600 : 0, fout: '', uur, gas }; }
      case 'prijs_set': { if (q.aan !== '0' && q.aan !== '1') return fail('aan moet 0 of 1 zijn'); const o = { on: q.aan === '1', btw: +(q.btw === '1'), dag: +(q.dag === '1') };
        for (const [k, hi, d] of [['opslag', 1, 0], ['eb', 1, ''], ['aftrek', 1, 0], ['limiet', 2, .2], ['gopslag', 2, 0], ['geb', 3, ''], ['vast', 20, 0]]) { const v = nr(q[k], 0, hi, d); if (v === null || Number.isNaN(v)) return fail(k + ' klopt niet (0 tot ' + hi + ' euro)'); o[k] = k === 'eb' || k === 'geb' ? String(v) : v; }
        S.prijs = o; return { ok: true, on: o.on, prijzen: 48 }; }
      case 'prijs_haal': return S.prijs.on ? { ok: true } : fail('Zet eerst uurprijzen aan');
      case 'regels': return { ok: true, net: -1450, prijzen: S.prijs.on, monitor: true, regels: S.regels.map(r => ({ ...r, plan: r.soort !== 'zon' && S.prijs.on ? plan(r) : [] })) };
      case 'regel_set': { const old = q.id ? S.regels.find(r => r.id === q.id) : null; if (q.id && !old) return fail('Onbekende regel');
        if (!['zon', 'goedkoop', 'blok', 'onder'].includes(q.soort)) return fail('Kies een soort regel'); if (q.type === 'hw' ? !S.hwDevs.some(d => d.ip === q.dev) : q.type !== 'zw' || !q.dev) return fail(q.type === 'hw' ? 'Onbekende HomeWizard-socket' : 'Kies een apparaat');
        const p1 = +String(q.p1).replace(',', '.'); if (q.soort === 'zon' && !(p1 >= 50 && p1 <= 20000)) return fail('Teruglevering: 50 tot 20000 watt'); if (/goedkoop|blok/.test(q.soort) && !(p1 >= 1 && p1 <= 23)) return fail('Aantal uren: 1 tot 23');
        const r = { id: q.id || 'r' + (Math.max(0, ...S.regels.map(x => +x.id.slice(1))) + 1), aan: q.aan !== '0', soort: q.soort, type: q.type, dev: q.dev, name: q.name || 'Apparaat', p1, p2: +(q.p2 || 5), p3: +(q.p3 || 100), p4: +(q.p4 || 5), mina: +(q.mina || 15), van: +(q.van || 0), tot: +(q.tot || 2400), sinds: 0, pauze: 0, fouten: 0 };
        if (old) S.regels[S.regels.indexOf(old)] = r; else { if (S.regels.length >= 10) return fail('Maximaal 10 regels'); S.regels.push(r); if (r.soort === 'zon') { r.sinds = nu - 1200; S.slimLog.push('2026-12-22 12:10 ' + r.name + ' aan: 1450 W teruglevering'); } } return { ok: true, id: r.id }; }
      case 'regel_del': if (!S.regels.some(r => r.id === q.id)) return fail('Onbekende regel'); S.regels = S.regels.filter(r => r.id !== q.id); return { ok: true };
      case 'regel_op': { const i = S.regels.findIndex(r => r.id === q.id); if (i < 0) return fail('Onbekende regel'); if (i) S.regels.splice(i - 1, 0, S.regels.splice(i, 1)[0]); return { ok: true }; }
      case 'regel_door': S.regels.forEach(r => { if (r.id === q.id) r.pauze = 0; }); return { ok: true };
      case 'log': return { ok: true, log: S.slimLog.join('\n') };
      default: return fail('op niet toegestaan');
    }
  }

  const vier = require('./mock-vier')(S, now);

  // request(path, query) -> {status, type, body}
  function request(path, query) {
    S.log.push(path + (query ? '?' + query : ''));
    const q = {};
    String(query || '').split('&').forEach(kv => { if (!kv) return; const i = kv.indexOf('=');
      const k = decodeURIComponent((i < 0 ? kv : kv.slice(0, i)).replace(/\+/g, ' '));
      q[k] = i < 0 ? '' : decodeURIComponent(kv.slice(i + 1).replace(/\+/g, ' ')); });
    if (path === '/happ_thermstat' && q.action === 'printTableInfo') {   // OpenTherm-tabel zoals de Toon hem geeft (enkele aanhalingstekens)
      const f = v => { const n = Math.round(v * 256); return [n >> 8 & 255, n & 255]; }, u = n => [n >> 8 & 255, n & 255], x = n => n.toString(16).padStart(2, '0');
      const rows = [[18, f(S.pressure), 5], [25, f(45.2), 5], [26, f(51.5), 5], [27, f(4.5), 0], [28, f(38.7), 5], [116, u(65535), 5], [120, u(4321), 5]];
      return { status: 200, type: 'text/plain', body: '[' + rows.map(([id, [h, l], up]) => `{'dataId':'${id}', 'value0':'${x(h)}', 'value1':'${x(l)}', 'updated':'${up}'}`).join(',\n') + ']\n' };
    }
    if (path === '/tsc/sensors') return { status: 200, type: 'application/json', body: JSON.stringify({ temperature: +(S.currentTemp / 100).toFixed(1), humidity: 54.2, tvoc: 11, eco2: 473, intensity: 56 }) + '\n' };
    if (path === '/boilerstatus/boilervalues.txt') return { status: 200, type: 'text/plain', body: JSON.stringify({ sampleTime: rdt(new Date(now())), measuredTime: rdt(new Date(now() - 60000)),
      boilerSetpoint: 48, roomTempSetpoint: S.currentSetpoint / 100, boilerPressure: S.pressure, roomTemp: S.currentTemp / 100, boilerOutTemp: 45.2, boilerInTemp: 38.7, boilerModulationLevel: S.modulation, dataStale: false }) };
    if (path.startsWith('/cgi-bin/')) {
      const name = path.slice(9);
      if (q.tok !== token) return name === 'update' ? { status: 200, type: 'text/plain', body: 'denied\n' } : { status: 200, type: 'application/json', body: JSON.stringify({ ok: false, error: 'geen toegang' }) };
      if (name === 'bxt') return { status: 200, type: 'application/json', body: JSON.stringify(bxt(q)) };
      if (name === 'ts') return { status: 200, type: 'application/json', body: JSON.stringify(tsCgi(q)) };
      if (name === 'app') return { status: 200, type: 'application/json', body: JSON.stringify(appCgi(q)) };
      if (name === 'hw') return { status: 200, type: 'application/json', body: JSON.stringify(hwCgi(q)) };
      if (name === 'slim') return { status: 200, type: 'application/json', body: JSON.stringify(slimCgi(q)) };
      if (/^(gezin|push|thuis|waak|vakantie)$/.test(name)) return { status: 200, type: 'application/json', body: JSON.stringify(vier(name, q)) };
      if (name === 'klimaat') return { status: 200, type: 'application/json', body: JSON.stringify(klimaatCgi(q)) };
      if (name === 'update') return { status: 200, type: 'text/plain', body: 'started\n' };
      return { status: 404, type: 'text/plain', body: 'not found' };
    }
    if (FIX.size && !/[?&]action=(set|update|change|basicCommand|SetHoliday|RemoveHoliday|roomSetpoint)/i.test('?' + (query || ''))) {
      const k = fkey(path, query); if (FIX.has(k)) return { status: 200, type: 'text/javascript;charset=utf-8', body: FIX.get(k) };
    }
    const app = path.replace(/^\//, '');
    const h = handlers[app];
    if (!h) return { status: 404, type: 'text/plain', body: 'not found' };
    const fn = h[q.action];
    if (!fn) return { status: 200, type: 'text/javascript;charset=utf-8', body: JSON.stringify({ result: 'error', error: 'no handler for action ' + q.action }) };
    return { status: 200, type: 'text/javascript;charset=utf-8', body: JSON.stringify(fn(q)) };
  }

  // climate.log zoals toon-monitor.sh schrijft: tijd,temp,setpoint,brander,modulatie
  function climateLog() {
    const L = [], t = Math.floor(now() / 1000);
    for (let i = 600; i > 0; i--) {
      const ts = t - i * 60, k = Math.floor(i / 120) % 2, temp = 1800 + (k ? (120 - i % 120) * 2 : (i % 120));
      L.push(`${ts},${temp},${k ? 2000 : 1800},${k ? 1 : 0},${k ? 40 : 0}`);
    }
    return L.join('\n') + '\n';
  }

  return { request, state: S, climateLog, token };
}

module.exports = { createMockToon, parseT, rdt };
