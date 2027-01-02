#!/usr/bin/env python3
"""vers.test.py MAP [BEELD]: krijgt iemand na een update echt de nieuwe app? Met en zonder service worker (https/localhost en gewoon http), ook zonder verbinding.
De webserver doet wat de Toon doet: wel Last-Modified, geen bewaartermijn. Een browser mag een oude pagina dan zelf nog dagen gebruiken."""
import functools, http.server, os, shutil, socket, sys, tempfile, threading, time
from selenium import webdriver
from selenium.webdriver.chrome.options import Options
from selenium.webdriver.chrome.service import Service
F = 0; N = 0; GEVRAAGD = []
def t(n, ok, x=''):
    global F, N; N += 1; F += not ok; print('  ✓ ' if ok else '  ✗ ', n, '' if ok else '| %s' % str(x)[:300])
def proef(naam, host, sw):
    print(naam); D = tempfile.mkdtemp(); P = D + '/app'; shutil.copytree(sys.argv[1], P); oud = time.time() - 40 * 86400
    for r, _, fs in os.walk(P): [os.utime(r + '/' + f, (oud, oud)) for f in fs]
    class H(http.server.SimpleHTTPRequestHandler):
        def log_message(s, *a): pass
        def do_GET(s): GEVRAAGD.append(s.path); return super().do_GET()
    poort = [0]
    def start():
        s = http.server.ThreadingHTTPServer(('', poort[0]), functools.partial(H, directory=P)); poort[0] = s.server_address[1]; threading.Thread(target=s.serve_forever, daemon=True).start(); return s
    s = start(); U = 'http://%s:%d/' % (host, poort[0]); o = Options(); [o.add_argument(a) for a in ('--headless=new', '--no-sandbox', '--disable-gpu', '--disable-dev-shm-usage')]
    b = webdriver.Chrome(service=Service(shutil.which('chromedriver') or '/app/chromedriver'), options=o); b.set_script_timeout(20)
    nieuw = lambda n: b.execute_script('return !!document.getElementById("nieuw%d")' % n)
    b.get(U); time.sleep(3); b.get('about:blank'); b.get(U); time.sleep(2); GEVRAAGD.clear(); b.get('about:blank'); b.get(U); time.sleep(3)
    t('service worker ' + ('actief' if sw else 'doet hier niet mee'), b.execute_script('return !!(navigator.serviceWorker&&navigator.serviceWorker.controller)') == sw)
    t('zonder update wordt er niet opnieuw geladen', b.execute_script('return performance.getEntriesByType("navigation")[0].type') == 'navigate')
    def update(n):
        i = open(P + '/index.html').read(); v = open(P + '/version.txt').read().strip(); w = 'v9.0.%d' % n; i = i.replace("HIER='%s'" % v, "HIER='%s'" % w) + '<i id="nieuw%d" hidden></i>' % n
        open(P + '/index.html', 'w').write(i); open(P + '/version.txt', 'w').write(w + '\n'); [os.utime(P + f, (oud + n * 60,) * 2) for f in ('/index.html', '/version.txt')]
    update(1); b.get('about:blank'); b.get(U); time.sleep(4); t('na een update bij openen de nieuwe app', nieuw(1))
    update(2); b.execute_script("window.__blijf=1;$('#sub').hidden=false;document.dispatchEvent(new Event('visibilitychange'))"); time.sleep(3); t('een open bladzijde blijft staan', b.execute_script('return window.__blijf') == 1)
    b.execute_script("$('#sub').hidden=true;document.dispatchEvent(new Event('visibilitychange'))"); time.sleep(4); t('terug naar de app: de nieuwe app', nieuw(2))
    open(P + '/version.txt', 'w').write('v9.9.9\n'); b.get('about:blank'); b.get(U); time.sleep(4); GEVRAAGD.clear(); time.sleep(4); b.execute_script("document.dispatchEvent(new Event('visibilitychange'))"); time.sleep(3)
    t('klopt het versiebestand niet, dan geen eindeloos herladen', not [x for x in GEVRAAGD if x == '/'], GEVRAAGD[:9])
    open(P + '/version.txt', 'w').write('<html>fout</html>'); b.execute_script("window.__blijf=2;document.dispatchEvent(new Event('visibilitychange'))"); time.sleep(3); t('rommel als versie: niets doen', b.execute_script('return window.__blijf') == 2)
    if sw:
        s.shutdown(); s.server_close(); b.get('about:blank'); b.get(U); time.sleep(15); t('zonder verbinding opent de app', nieuw(2)); t('en zegt dat de Toon niet bereikbaar is', 'niet bereikbaar' in b.execute_script('return document.body.innerText'))
        if len(sys.argv) > 2: b.save_screenshot(sys.argv[2])
        s = start(); b.get(U); time.sleep(3); t('verbinding terug: weer de app', nieuw(2)); k = b.execute_async_script('caches.keys().then(arguments[0])'); t('er blijft één opslag over', len(k) == 1, k)
    b.quit(); s.shutdown(); shutil.rmtree(D)
proef('https of localhost (met service worker)', '127.0.0.1', True)
proef('gewoon http op wifi (zonder service worker)', socket.gethostbyname(socket.gethostname()), False)
print('\n%d geslaagd, %d mislukt' % (N - F, F)); sys.exit(F > 0)
