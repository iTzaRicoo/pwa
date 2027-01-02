#!/usr/bin/env node
// Controleert de shellscripts tegen wat een echte Toon 2 kent (BusyBox 1.27.2, curl 7.65.3).
// De lijsten in test/toonroot/ komen van een echte Toon 2 (firmware base-nxt-uni):
//   busybox-applets.txt  busybox --list          ash-builtins.txt  wat 'type' een builtin noemt
//   commands.txt         alle programma's in PATH (naam, busybox|link|prog, pad)
//   help.txt             '<applet> --help' van elke applet en 'curl --help'
// Gecontroleerd per script in public/:
//   1. elk commando bestaat op de Toon (builtin, applet, programma of functie uit de scripts zelf);
//   2. elke korte optie van een BusyBox-applet staat in de hulptekst van die applet op de Toon,
//      en elke curl-optie in 'curl --help' van de Toon;
//   3. constructies waarvan vaststaat dat ze op de Toon niet werken ('command -v', 'head -c', 'od -N', ...).
// Een regel die bewust iets gebruikt dat de Toon niet heeft (met een terugval) krijgt '# toon-lint: ok <reden>'.
// Gebruik: node test/busybox-lint.js [bestand...]     (zonder bestanden: alle public/*.sh)
'use strict';
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..'), TR = path.join(__dirname, 'toonroot');
const lines = f => fs.readFileSync(path.join(TR, f), 'utf8').split('\n').map(s => s.trim()).filter(Boolean);
const APPLETS = new Set(lines('busybox-applets.txt'));
const BUILTINS = new Set(lines('ash-builtins.txt'));
const PROGS = new Map(lines('commands.txt').map(l => { const [n, k, p] = l.split(/\s+/); return [n, { kind: k, path: p }]; }));
const KEYWORDS = new Set(['if', 'then', 'else', 'elif', 'fi', 'for', 'while', 'until', 'do', 'done', 'case', 'esac', 'in', 'function', '!', '{', '}', '(', ')', ';;', 'time']);

// ---- hulpteksten: welke opties kent elke applet, en welke nemen een waarde ----
const HELP = {};
{ let cur = null;
  for (const l of fs.readFileSync(path.join(TR, 'help.txt'), 'utf8').split('\n')) {
    const m = /^@@@ (\S+)$/.exec(l); if (m) { cur = m[1]; HELP[cur] = ''; continue; }
    if (cur) HELP[cur] += l + '\n';
  } }
function bbOpts(applet) {
  const h = HELP[applet]; if (h == null) return null;
  const flags = new Set(), arg = new Set();
  // Usage-regel(s): [-abc] groepen en [-m N]
  const usage = (h.match(/Usage:[\s\S]*?\n\n/) || [''])[0];
  for (const g of usage.matchAll(/\[-([A-Za-z0-9]+)\]/g)) for (const c of g[1]) flags.add(c);
  for (const g of usage.matchAll(/\[-([A-Za-z0-9])[ |]([A-Z][A-Z0-9_]*|[a-z]+)/g)) { flags.add(g[1]); arg.add(g[1]); }
  for (const g of usage.matchAll(/-([A-Za-z0-9])\b/g)) flags.add(g[1]);
  // optieregels: "\t-n N[kbm]\tPrint first N lines" of "\t-q\tQuiet"
  for (const l of h.split('\n')) {
    // ook '-R,-r' en '-d,-P': meerdere letters voor dezelfde optie
    const m = /^\s+-([A-Za-z0-9])((?:,-[A-Za-z0-9])*)(?:,\s*--[\w-]+)?(\s+([A-Z][A-Z0-9_\[\]|.]*|[a-z]+\b(?=\s{2}|\t)))?/.exec(l);
    if (m) { const ls = [m[1], ...(m[2].match(/[A-Za-z0-9]/g) || [])]; for (const c of ls) { flags.add(c); if (m[4]) arg.add(c); } }
    for (const g of l.matchAll(/(?:^|\s)-([A-Za-z0-9]) ([A-Z][A-Z0-9_]*)\b/g)) { flags.add(g[1]); arg.add(g[1]); }
  }
  return { flags, arg };
}
function curlOpts() {
  const h = HELP.curl || '', short = new Set(), long = new Set(), arg = new Set();
  for (const l of h.split('\n')) {
    const m = /^\s*(?:-([A-Za-z0-9#:]),\s*)?--([\w-]+)(\s+<[^>]+>)?/.exec(l); if (!m) continue;
    if (m[1]) { short.add(m[1]); if (m[3]) arg.add(m[1]); }
    long.add(m[2]); if (m[3]) arg.add('--' + m[2]);
  }
  return { short, long, arg };
}
const CURL = curlOpts();

// ---- shell ruwweg ontleden ----
// scan(): hele bestand teken voor teken. Enkele aanhalingstekens (awk/sed-programma's, ook over regels)
// worden 'Q'; van dubbele blijven alleen de $( )- en `-delen over (apart nagekeken); commentaar en
// heredoc-inhoud (gegevens) vallen weg. Resultaat: [regelnummer, code] per regel.
function scan(text, line0) {
  const out = []; let cur = '', ln = line0, start = line0, i = 0, pendingHere = [];
  const push = () => { out.push([start, cur]); cur = ''; };
  const body = (open, close, j) => { let d = 1, k = j; while (k < text.length && d) { const c = text[k];
      if (c === '\\') { k += 2; continue; } if (c === "'" ) { const e = text.indexOf("'", k + 1); k = e < 0 ? text.length : e + 1; continue; }
      if (c === '"') { k++; while (k < text.length && text[k] !== '"') { if (text[k] === '\\') k++; k++; } k++; continue; }
      if (c === open) d++; else if (c === close) d--; k++; } return k; };
  while (i < text.length) {
    const c = text[i];
    if (c === '\\') { if (text[i + 1] === '\n') { ln++; i += 2; cur += ' '; continue; } cur += text.slice(i, i + 2); i += 2; continue; }
    if (c === "'") { const e = text.indexOf("'", i + 1), seg = text.slice(i, e < 0 ? text.length : e + 1); ln += (seg.match(/\n/g) || []).length; cur += 'Q'; i = e < 0 ? text.length : e + 1; continue; }
    if (c === '"') {
      let j = i + 1;
      while (j < text.length && text[j] !== '"') {
        if (text[j] === '\\') { j += 2; continue; }
        if (text.startsWith('$((', j)) { j = body('(', ')', j + 3); continue; }
        if (text.startsWith('$(', j)) { const k = body('(', ')', j + 2); for (const e of scan(text.slice(j + 2, k - 1), ln + (text.slice(i, j).match(/\n/g) || []).length)) out.push(e); j = k; continue; }
        if (text[j] === '`') { const k = text.indexOf('`', j + 1); for (const e of scan(text.slice(j + 1, k), ln)) out.push(e); j = k + 1; continue; }
        j++;
      }
      ln += (text.slice(i, j).match(/\n/g) || []).length; cur += 'Q'; i = j + 1; continue;
    }
    if (c === '#' && (i === 0 || /[\s;&|(]/.test(text[i - 1]))) { const e = text.indexOf('\n', i); if (/^#\s*toon-lint:\s*ok\b/.test(text.slice(i, e < 0 ? text.length : e))) cur += ' #TOONLINTOK'; i = e < 0 ? text.length : e; continue; }
    if (text.startsWith('<<', i) && text[i + 2] !== '<') {
      const m = /^<<(-?)\s*(['"]?)([A-Za-z_]\w*)\2/.exec(text.slice(i));
      if (m) { pendingHere.push({ tab: !!m[1], end: m[3] }); cur += '<H'; i += m[0].length; continue; }
    }
    if (c === '\n') {
      push(); ln++; i++; start = ln;
      while (pendingHere.length) { const h = pendingHere.shift();
        while (i < text.length) { const e = text.indexOf('\n', i), l = text.slice(i, e < 0 ? text.length : e); i = e < 0 ? text.length : e + 1; ln++; if ((h.tab ? l.replace(/^\t+/, '') : l) === h.end) break; }
        start = ln; }
      continue;
    }
    cur += c; i++;
  }
  if (cur) push();
  return out;
}
// case-patronen ('zon)', '*)', 'a|b)') weghalen: na 'in' of ';;' binnen een case-blok
function stripCase(entries) {
  let depth = 0;
  return entries.map(([n, code]) => {
    let o = '', rest = code, afterIn = depth > 0;
    while (true) {
      if (afterIn) { const m = /^\s*\(?[^\s;()|<>&]+(\s*\|\s*[^\s;()|<>&]+)*\)/.exec(rest); if (m && !/^\s*(esac|done|fi)\b/.test(rest)) { o += ' ;'; rest = rest.slice(m[0].length); } afterIn = false; }
      const m = /\bcase\b[^;]*?\bin\b|;;|\besac\b/.exec(rest);
      if (!m) { o += rest; break; }
      o += rest.slice(0, m.index + m[0].length); rest = rest.slice(m.index + m[0].length);
      if (m[0] === 'esac') depth = Math.max(0, depth - 1); else { if (m[0] !== ';;') depth++; afterIn = true; }
    }
    return [n, o];
  });
}
// $(( ... )) en (( ... )) met geneste haakjes vervangen door N
function arith(code) {
  let o = '', i = 0;
  while (i < code.length) {
    const st = code.startsWith('$((', i) ? 3 : code.startsWith('((', i) ? 2 : 0;
    if (!st) { o += code[i++]; continue; }
    let d = 2, k = i + st;
    while (k < code.length && d > 0) { if (code[k] === '(') d++; else if (code[k] === ')') d--; k++; }
    o += 'N'; i = k;
  }
  return o;
}
function segments(code) {
  code = arith(code.replace(/\$\{[^}]*\}/g, 'V'));
  return code.split(/\$\(|`|\|\||&&|[;|&(){}]|\b(?:then|do|else|elif|if|while|until)\b|!(?=\s)/).map(s => s.trim()).filter(Boolean);
}
function words(seg) { return seg.split(/\s+/).filter(Boolean); }

const files = process.argv.slice(2).length ? process.argv.slice(2) : fs.readdirSync(path.join(ROOT, 'public')).filter(f => f.endsWith('.sh')).map(f => path.join(ROOT, 'public', f));
// functies uit alle scripts (scripts lezen elkaars functies in met '.')
const FUNCS = new Set();
for (const f of fs.readdirSync(path.join(ROOT, 'public')).filter(f => f.endsWith('.sh')))
  for (const m of fs.readFileSync(path.join(ROOT, 'public', f), 'utf8').matchAll(/(?:^\s*|[;&{]\s*)([A-Za-z_][\w]*)\s*\(\)\s*\{/gm)) FUNCS.add(m[1]);

const errors = [];
// In awk-programma's (die hieronder als tekst tellen): dingen die op een computer werken en op de Toon stil misgaan. Gezien op een echte Toon, 1-1-2027
for (const f of fs.readdirSync(path.join(ROOT, 'public')).filter(f => f.endsWith('.sh'))) fs.readFileSync(path.join(ROOT, 'public', f), 'utf8').split('\n').forEach((l, i) => {
  if (/^\s*#/.test(l)) return;
  if (/[A-Za-z_]\w* \([A-Za-z_]\w*\s*\?[^)]/.test(l)) errors.push(`${f}:${i + 1}: awk: 'naam (x?..' leest de Toon als een functie-aanroep; zet de keuze ervoor in een eigen opdracht`);
  if (/[)\]\w]\^[0-9]/.test(l) && !/grep|sed |case |\[\^/.test(l)) errors.push(`${f}:${i + 1}: awk: machtsverheffen kan niet op elke Toon; vermenigvuldig`);
});
const BAD = [
  [/\bcommand\s+-[vV]\b|(^|[;&|(]\s*)command\s/, "'command' bestaat niet in de sh van de Toon (BusyBox 1.27.2); gebruik 'type x >/dev/null 2>&1' of 'which'"],
  [/\bhead\s+-c/, "'head -c' kent BusyBox 1.27.2 niet; gebruik dd bs=1 count=N"],
  [/\bod\s+(-\w*\s+)*-N/, "'od -N' kent BusyBox 1.27.2 niet"],
  [/\becho\s+-e\b/, "'echo -e' is niet overdraagbaar; gebruik printf"],
  [/\bsed\s+(-\w+\s+)*-r\b/, "gebruik 'sed -E' niet 'sed -r' niet nodig; houd het bij basis-regex"],
  [/\breadarray\b|\bmapfile\b|\bdeclare\b|\btypeset\b/, 'bash-only'],
  [/<<<|\bfunction\s+\w+\s*\{|\$\{[A-Za-z_]+\^\^?\}|\$\{[A-Za-z_]+,,?\}|\$\{!/, 'bash-only syntax'],
  [/\$RANDOM\b/, '$RANDOM is in ash niet altijd aanwezig; gebruik /dev/urandom'],
  [/\bgrep\s+(-\w+\s+)*-P/, "'grep -P' (Perl-regex) kent BusyBox niet"],
  [/\bdate\s+.*--date\b|\bdate\s+-d\s+["']?(now|tomorrow|yesterday|next|last|[0-9]+ (day|hour|min))/, "BusyBox date begrijpt geen 'tomorrow'/'+1 day'; reken met date +%s"],
];

function check(file) {
  const text = fs.readFileSync(file, 'utf8').replace(/^#![^\n]*/, ''), rel = path.relative(ROOT, file), srcL = text.split('\n');
  for (const [n, code0] of stripCase(scan(text, 1))) {
    const allow = /#TOONLINTOK/.test(code0) || /#\s*toon-lint:\s*ok\b/.test(srcL[n - 1] || ''), code = code0.replace(/#TOONLINTOK.*/, '');
    let seg = '';
    const err = m => { if (!allow) errors.push(`${rel}:${n}: ${m}\n      ${(srcL[n - 1] || '').trim().slice(0, 160)}` + (process.env.LINTDEBUG ? `\n      [segment] ${seg} [code] ${code}` : '')); };
    for (const [re, msg] of BAD) if (re.test(code)) err(msg);
    for (seg of segments(code)) {
      let w = words(seg);
      while (w.length && (/^[A-Za-z_][\w]*=/.test(w[0]) || /^[0-9]*[<>]/.test(w[0]))) w.shift();
      if (!w.length) continue;
      let cmd = w[0];
      if (KEYWORDS.has(cmd) || (/^[$"'Q\]]|^N$|^V$|^\d|^[-+*\/=:%.,<>]|^\\/.test(cmd))) continue;
      if (cmd === 'exec' || cmd === 'nohup' || cmd === 'env') { w = w.slice(1).filter(x => !/^[A-Za-z_]\w*=/.test(x)); if (!w.length) continue; cmd = w[0]; if (/^[$"Q]/.test(cmd)) continue; }
      let base = cmd;
      if (cmd.includes('/')) {
        base = cmd.split('/').pop();
        if (!PROGS.has(base) && !APPLETS.has(base)) { if (/^\/(bin|sbin|usr)\//.test(cmd)) err(`'${cmd}' bestaat niet op de Toon`); continue; }
      }
      if (cmd === 'busybox' && w[1] && /^[a-z]/.test(w[1])) {
        if (!APPLETS.has(w[1])) err(`'busybox ${w[1]}': die applet heeft BusyBox op de Toon 2 niet`);
        else checkOpts(w[1], w.slice(2), err);
        continue;
      }
      if (BUILTINS.has(base) || FUNCS.has(base) || KEYWORDS.has(base)) continue;
      if (!PROGS.has(base) && !APPLETS.has(base)) { err(`'${base}' bestaat niet op de Toon`); continue; }
      const p = PROGS.get(base);
      if (base === 'curl') checkCurl(w.slice(1), err);
      else if ((!p || p.kind === 'busybox') && APPLETS.has(base)) checkOpts(base, w.slice(1), err);
    }
  }
}
const SKIP_OPTS = new Set(['find', 'kill', 'killall', 'test', '[', '[[', 'expr', 'printf', 'echo', 'tr', 'ip', 'iptables', 'xargs', 'nc', 'start-stop-daemon', 'dd', 'sh', 'ash']);
function checkOpts(applet, args, err) {
  if (SKIP_OPTS.has(applet)) return;
  const o = bbOpts(applet); if (!o) return;
  for (let i = 0; i < args.length; i++) {
    const a = args[i];
    if (a === '--') break;
    if (!/^-[A-Za-z0-9]/.test(a) || /^-\d+$/.test(a) && applet !== 'head' && applet !== 'tail') break;
    for (let j = 1; j < a.length; j++) {
      const c = a[j];
      if (!o.flags.has(c)) { err(`'${applet} -${c}': die optie kent ${applet} van BusyBox 1.27.2 op de Toon niet`); break; }
      if (o.arg.has(c)) { if (j === a.length - 1) i++; break; }
    }
  }
}
function checkCurl(args, err) {
  for (let i = 0; i < args.length; i++) {
    const a = args[i];
    if (/^--[\w-]+/.test(a)) { const n = a.slice(2).split('=')[0]; if (!CURL.long.has(n)) err(`'curl --${n}' kent curl 7.65.3 op de Toon niet`); else if (CURL.arg.has('--' + n) && !a.includes('=')) i++; continue; }
    if (!/^-[A-Za-z0-9#:]/.test(a)) continue;
    for (let j = 1; j < a.length; j++) {
      const c = a[j];
      if (!CURL.short.has(c)) { err(`'curl -${c}' kent curl 7.65.3 op de Toon niet`); break; }
      if (CURL.arg.has(c)) { if (j === a.length - 1) i++; break; }
    }
  }
}
for (const f of files) check(f);
// syntaxis met BusyBox-sh (zoals 'sh -n' op de Toon; de zelftest doet hetzelfde op de Toon zelf)
{ const { spawnSync } = require('child_process');
  if (spawnSync('busybox', ['true']).status === 0) for (const f of files) {
    const r = spawnSync('busybox', ['sh', '-n', f], { encoding: 'utf8' });
    if (r.status !== 0) errors.push(`${path.relative(ROOT, f)}: syntaxfout (busybox sh -n): ${(r.stderr || '').trim()}`);
  } else console.log('  (busybox ontbreekt: syntaxcontrole met sh -n overgeslagen)'); }
// de pagina moet weten bij welke versie ze hoort, anders merkt ze niet dat ze verouderd is
{ const v = fs.readFileSync(path.join(ROOT, 'public/version.txt'), 'utf8').trim(), h = (/const HIER='([^']+)'/.exec(fs.readFileSync(path.join(ROOT, 'public/index.html'), 'utf8')) || [])[1], p = 'v' + JSON.parse(fs.readFileSync(path.join(ROOT, 'package.json'), 'utf8')).version;
  if (v !== h || v !== p) errors.push(`versies lopen uiteen: version.txt ${v}, index.html ${h}, package.json ${p}`); }
if (errors.length) { console.log(errors.map(e => '  ✗  ' + e).join('\n')); console.log(`\nBusyBox-lint: ${errors.length} probleem/problemen in ${files.length} scripts`); process.exit(1); }
console.log(`  ✓  BusyBox-lint: ${files.length} scripts gebruiken alleen wat de Toon 2 kent (BusyBox 1.27.2, curl 7.65.3)`);
