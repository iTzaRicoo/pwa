#!/usr/bin/env python3
"""browser.test.py ADRES: de app in een echte browser (Selenium), tegen de nagebootste Toon (MOCK=1 node server.js).
Hier staat wat de andere tests niet kunnen zien: snel tikken, een trage of kapotte Toon, de terugknop, kopieren zonder https."""
import json, sys, time, shutil
from selenium import webdriver
from selenium.webdriver.chrome.options import Options
from selenium.webdriver.chrome.service import Service
from selenium.webdriver.common.by import By
U = sys.argv[1]; G = F = 0
def t(n, ok, x=''):
    global G, F
    if ok: G += 1; print('  ✓ ', n)
    else: F += 1; print('  ✗ ', n, '|', str(x)[:200])
HAAK = """window.__q=[];window.__e=[];window.__traag=window.__traag||{};window.__stuk=window.__stuk||null;
addEventListener('error',e=>__e.push('error: '+e.message));addEventListener('unhandledrejection',e=>{const r=e.reason;__e.push('belofte: '+(r&&r.message||r))});
const f0=window.fetch;window.fetch=async(u,o)=>{u=String(u);__q.push(u);for(const k in __traag)if(u.includes(k))await new Promise(r=>setTimeout(r,__traag[k]));
if(__stuk&&/happ_|hcb_|hdrv_|tsc|boiler|cgi/.test(u)){if(__stuk=='weg')throw new TypeError('Failed to fetch');if(__stuk=='html')return new Response('<html>502</html>',{status:200});if(__stuk=='leeg')return new Response('{}',{status:200});if(__stuk=='fout')return new Response('{"result":"error","ok":false,"error":"nee"}',{status:200});if(__stuk=='500')return new Response('x',{status:500})}
return f0(u,o)};"""
def nieuw(voor='', w=390, h=844):
    o = Options(); [o.add_argument(a) for a in ('--headless=new', '--no-sandbox', '--disable-gpu', '--disable-dev-shm-usage')]; o.add_experimental_option('mobileEmulation', {'deviceMetrics': {'width': w, 'height': h, 'pixelRatio': 1, 'touch': True}})
    b = webdriver.Chrome(service=Service(shutil.which('chromedriver') or '/app/chromedriver'), options=o); b.set_script_timeout(60); b.execute_cdp_cmd('Page.addScriptToEvaluateOnNewDocument', {'source': voor + HAAK}); b.get(U); return b
def js(b, s, *a): return b.execute_script(s, *a)
def gezet(b): return [u for u in js(b, 'return __q') if 'etpoint=' in u]
def fouten(b): return js(b, 'return __e')
def dicht(b):
    try: b.switch_to.alert.accept()
    except Exception: pass
print('Temperatuurknoppen')
b = nieuw("window.__traag={getThermostatInfo:5000};"); time.sleep(1); js(b, 'ct(50)'); time.sleep(3.2)
t('tikken voordat de Toon antwoordde stuurt niets', not gezet(b), gezet(b)); t('en laat geen 0,0 graden zien', '0,0°' not in js(b, "return $('#cur').textContent+$('#nx').textContent"), js(b, "return $('#cur').textContent+$('#nx').textContent")); b.quit()
b = nieuw(); time.sleep(3); s0 = js(b, 'return T.set'); js(b, '__q=[];ct(50)'); time.sleep(2.35); js(b, 'ct(50)'); time.sleep(9); z = gezet(b)
t('tweede tik tijdens de controle telt mee', z and z[-1].endswith('=%d' % (s0 + 100)), (s0, z)); t('en het scherm klopt', js(b, 'return T.set') == s0 + 100, js(b, 'return T.set'))
js(b, '__q=[];ct(-50);sm(3)'); time.sleep(6); t('een stand kiezen laat een halve temperatuurtik vervallen', not gezet(b), gezet(b)); t('de stand staat goed', js(b, 'return T.act') == 3, js(b, 'return T.act')); b.quit()
print('Terugknop en niet opgeslagen werk')
b = nieuw(); time.sleep(3); js(b, 'pg()'); time.sleep(2); b.back(); time.sleep(.6); t('terugknop sluit de pagina, niet de app', js(b, "return $('#sub').hidden&&location.href") and b.current_url.rstrip('/') == U.rstrip('/'), b.current_url)
js(b, 'pg()'); time.sleep(2); js(b, 'pe(1);peAdd()'); time.sleep(.3); js(b, 'setTimeout(()=>terug(),50)'); time.sleep(.8)
try: a = b.switch_to.alert; tekst = a.text; a.dismiss()
except Exception as e: tekst = ''
t('vraagt of je wijzigingen weg mogen', 'niet opgeslagen' in tekst, tekst); time.sleep(.4); t('nee: je blijft waar je was', js(b, "return !$('#sub').hidden&&$('#st').textContent").startswith('Programma '), js(b, "return $('#st').textContent"))
js(b, 'setTimeout(()=>terug(),50)'); time.sleep(.6); dicht(b); time.sleep(2); t('ja: terug naar de week', js(b, "return $('#st').textContent") == 'Weekprogramma', js(b, "return $('#st').textContent")); js(b, 'terug()'); time.sleep(.6); t('en dan dicht', js(b, "return $('#sub').hidden"))
js(b, 'pg()'); time.sleep(2); js(b, 'pe(1);ED[0].s=(ED[0].s+1)%4;peSave()'); time.sleep(6); t('na opslaan heet de pagina weer Weekprogramma', js(b, "return $('#st').textContent") == 'Weekprogramma', js(b, "return $('#st').textContent")); js(b, 'terug()'); time.sleep(.5)
print('Kopieren, toetsenbord, grafiek')
js(b, 'snel()'); time.sleep(2); k = b.find_element(By.CSS_SELECTOR, '#sb .kv button'); k.click(); time.sleep(.4); t('kopieren werkt ook zonder https', js(b, "return $('#toast').textContent") == 'Gekopieerd', js(b, "return $('#toast').textContent")); js(b, 'terug()'); time.sleep(.5)
js(b, "tab(4)"); time.sleep(1.5); js(b, "document.querySelectorAll('#mlist .row')[1].focus();document.activeElement.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true}))"); time.sleep(1); t('menu met het toetsenbord', not js(b, "return $('#sub').hidden")); js(b, 'terug()'); time.sleep(.5)
js(b, "tab(1)"); time.sleep(4); js(b, "for(const k in GC)delete GC[k];GT='Stroom';GP='D';__traag={elec_quantity:1500};gr();setTimeout(()=>{GT='Gas';gr()},300)"); time.sleep(5); js(b, '__traag={}'); g = js(b, "return [$('#gr div').textContent,GD.reduce((a,x)=>a+(x.v||0),0),$('#gch').textContent]"); w = js(b, "GT='Gas';return gData().then(d=>d.reduce((a,x)=>a+(x.v||0),0))")
t('snel wisselen: de grafiek hoort bij de titel', g[0].startswith('Gas') and abs(g[1] - w) < .01, (g, w)); t('geen fouten in de pagina', not fouten(b), fouten(b)); b.quit()
print('Een kapotte of onbereikbare Toon: alle pagina\'s openen')
for wat in ('weg', '500', 'html', 'leeg', 'fout'):
    b = nieuw("window.__stuk='%s';" % wat); time.sleep(2.5); n = js(b, 'return MENU.length'); mis = []
    for i in range(5): js(b, 'tab(%d)' % i); time.sleep(.35)
    for i in range(n):
        js(b, 'tab(4);MENU[%d][3]()' % i); time.sleep(.45); dicht(b)
        x = js(b, "return document.body.innerText"); [mis.append((i, w)) for w in ('undefined', 'NaN', '[object') if w in x]
    js(b, "tab(0);T.ld=1;rt();rS();rA()"); t("'%s': geen fouten" % wat, not fouten(b), sorted(set(fouten(b)))[:4]); t("'%s': nergens undefined of NaN" % wat, not mis, mis); b.quit()
print('Alle pagina\'s met een gezonde Toon')
b = nieuw(); time.sleep(4); mis = []; dichtgeklapt = []
for i in range(5): js(b, 'tab(%d)' % i); time.sleep(1); x = js(b, 'return document.body.innerText'); [mis.append(('tab', i, w)) for w in ('undefined', 'NaN', '[object') if w in x]
for i in range(js(b, 'return MENU.length')):
    if 'Scherm van' in js(b, 'return MENU[%d][1]' % i): continue
    js(b, 'tab(4);MENU[%d][3]()' % i); time.sleep(1.5); dicht(b); dichtgeklapt += [js(b, 'return MENU[%d][1]' % i)] if js(b, "return $('#sub').hidden") and 'Status' not in js(b, 'return MENU[%d][1]' % i) else []; x = js(b, 'return document.body.innerText'); [mis.append((js(b, 'return MENU[%d][1]' % i), w)) for w in ('undefined', 'NaN', '[object') if w in x]
t('elke pagina gaat open en blijft open', not dichtgeklapt, dichtgeklapt); js(b, 'terug()'); time.sleep(.6); t('en een keer terug sluit hem', js(b, "return $('#sub').hidden")); t('geen fouten', not fouten(b), fouten(b)); t('nergens undefined of NaN', not mis, mis); b.quit()

print('Versie 4: thuis, waarom, ketelwacht, vakantie, rechten')
b = nieuw(); time.sleep(3); js(b, 'thuis()'); time.sleep(1.5); t('zonder telefoons kan de regeling niet aan', js(b, "return document.querySelector('#sb .tg').getAttribute('onclick')") is None)
js(b, "$('#thN').value='<b>Sam</b>';thErbij()"); time.sleep(1.5); t('telefoon erbij, naam als tekst en niet als opmaak', '<b>Sam</b>' in js(b, "return $('#sb').innerText") and not js(b, "return !!document.querySelector('#sb b b')")); js(b, 'thSet({aan:1})'); time.sleep(1.5); t('aangezet', js(b, 'return TH.aan') == 1); js(b, 'thKop(TH.personen[0].id)'); time.sleep(1.2); t('snelkoppeling heeft een eigen sleutel, niet het token', 'stand=onderweg' in js(b, "return $('#sb').innerText") and 'tok=' not in js(b, "return $('#sb').innerText"))
js(b, 'waarom()'); time.sleep(1.5); t('waarom: de delen tellen op tot het verschil', js(b, "const u=WD;return Math.abs(wDelen(u).reduce((a,x)=>a+x[0],0)-(u.kosten-u.gewoon.kosten))<0.06")); t('het weer staat bovenaan', 'kouder buiten' in js(b, 'return wDelen(WD)[0][1]')); js(b, 'wDag(WA.dagen[20][0])'); time.sleep(1); t('andere dag gekozen', js(b, 'return WD.dag==WA.dagen[20][0]')); js(b, 'wDag(WA.dagen[2][0])'); time.sleep(1); t('te weinig dagen: dat staat er', 'vijf dagen nodig' in js(b, "return $('#sb').innerText"))
js(b, 'waak()'); time.sleep(1.2); t('ketelwacht meldt de druk', 'Er is iets om op te letten' in js(b, "return $('#sb').innerText")); js(b, 'vk()'); time.sleep(2); js(b, "vwZet('warm',1)"); time.sleep(1); t('warm terug staat bij de vakantie', js(b, "return !!document.querySelector('#vkW .tg.on')"))
js(b, 'notif()'); time.sleep(2); t('zonder https: uitleg in plaats van een knop die niets doet', 'Buitenshuis' in js(b, "return $('#pKa').innerText") and js(b, "return !document.querySelector('#pKa .tg')"))
js(b, 'gezin()'); time.sleep(2.5); js(b, "GZ._aan=true;rGz();$('#gzT').value='kijken';gzSave()"); time.sleep(1.5); t('rechten zonder code: geweigerd', js(b, 'return MIJ.aan') is False); js(b, "$('#gzC').value='4711';gzSave()"); time.sleep(2.5); t('deze telefoon blijft beheerder', js(b, "return MIJ.aan&&MIJ.rol") == 'beheer'); n = js(b, "return document.querySelectorAll('#mlist .row').length")
js(b, 'slZet("");lMij()'); time.sleep(1.5); t('een andere telefoon mag alleen kijken', js(b, 'return MIJ.rol') == 'kijken'); t('en ziet alleen wat hij mag', js(b, "return document.querySelectorAll('#mlist .row').length") < n - 8 and 'Temperatuurstanden' not in js(b, "return $('#mlist').innerText")); js(b, 'closeSub();tab(0)'); time.sleep(1); t('knoppen doen het niet', js(b, "return getComputedStyle(document.querySelector('#sheet .cb')).pointerEvents") == 'none')
js(b, 'gezin()'); time.sleep(1.5); js(b, "$('#gzC').value='1';gzCode()"); time.sleep(1); t('verkeerde code: nog steeds kijken', js(b, 'return MIJ.rol') == 'kijken'); js(b, "$('#gzC').value='4711';gzCode()"); time.sleep(2.5); t('goede code: beheerder', js(b, 'return MIJ.rol') == 'beheer'); js(b, "GZ._aan=false;rGz();gzSave()"); time.sleep(1.5); t('weer uit', js(b, 'return MIJ.aan') is False); t('geen fouten', not fouten(b), fouten(b)); b.quit()
b = nieuw(); time.sleep(2); b.get(U + "#waak"); b.refresh(); time.sleep(4); t('een melding opent meteen de goede pagina', js(b, "return $('#st').textContent") == 'Ketelwacht'); b.quit()
print('Versie 4.0.2')
b = nieuw(); time.sleep(3); js(b, 'pg()'); time.sleep(2); js(b, 'pKop(2)'); time.sleep(.6); t('kopieerteken: Kopieer naar staat bovenaan in beeld', js(b, "const c=$('.cpd').closest('.card').getBoundingClientRect(),h=document.querySelector('.sh').getBoundingClientRect();return c.top>=h.bottom-2&&c.top<h.bottom+innerHeight*.75"), js(b, "return [$('.cpd').closest('.card').getBoundingClientRect().top,$('#sub').scrollTop]"))
js(b, 'klim()'); time.sleep(2); t('stooklijn opent', 'OpenTherm' in js(b, "return $('#sb').innerText")); js(b, 'adv()'); time.sleep(2); t('ketel: alle vier de antwoorden', js(b, "return ['GetTempOffset','GetDhwSettings','GetChSettings','GetBoilerType'].every(x=>AV[x])")); js(b, 'adv();terug()'); time.sleep(2); t('weggegaan tijdens laden: blijft weg', js(b, "return $('#sub').hidden")); t('geen fouten', not fouten(b), fouten(b)); b.quit()
print('\n%d geslaagd, %d mislukt' % (G, F)); sys.exit(F > 0)
