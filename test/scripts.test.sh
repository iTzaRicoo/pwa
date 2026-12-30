#!/bin/bash
# Test de shellscripts zoals ze op de Toon draaien: met BusyBox (sh, httpd, awk, tar, sha256sum),
# een nagebootste Toon (mock via server.js), een nep-pkgs.tailscale.com en een nep-Tailscale.
# Raakt /etc/inittab en /mnt/data niet aan (alles via TPWA_* in een tijdelijke map).
# Gebruik: bash test/scripts.test.sh      (nodig: busybox, curl, python3, node)
set -u
cd "$(dirname "$0")/.."; ROOT=$PWD
W=$(mktemp -d /tmp/tpwa-test.XXXX); PASS=0; FAILN=0; PIDS=""
cleanup() { for p in $PIDS; do kill $p 2>/dev/null; done; pkill -f "$W" 2>/dev/null; rm -rf "$W"; }
trap cleanup EXIT
ok() { PASS=$((PASS+1)); echo "  ✓  $1"; }
no() { FAILN=$((FAILN+1)); echo "  ✗  $1"; [ -n "${2:-}" ] && echo "       $2"; }
waitfor() { for i in $(seq 1 ${2:-30}); do eval "$1" && return 0; sleep 1; done; return 1; }

# PATH met alleen BusyBox-applets plus curl en python3 (zoals de Toon, op python3 na voor de nep-daemon)
# alleen de applets die ook in BusyBox 1.27.2 van een echte Toon 2 zitten (test/toonroot/busybox-applets.txt);
# 'busybox httpd' blijft via het busybox-programma zelf bereikbaar (update-server.sh kiest dan die)
mkdir -p "$W/bin"; for a in $(busybox --list); do grep -qxF "$a" test/toonroot/busybox-applets.txt && ln -s "$(command -v busybox)" "$W/bin/$a"; done
NODE=$(command -v node); ln -sf "$(command -v busybox)" "$W/bin/busybox"
ln -sf "$(command -v curl)" "$W/bin/curl"; ln -sf "$(command -v python3)" "$W/bin/python3"
# zoals op de Toon: 'ps' (procps) toont zonder opties geen argumenten, scripts mogen er niet op leunen
# en BusyBox 1.27.2 van de Toon 2 kent 'head -c' en 'od -N' niet
for x in head od; do rm -f "$W/bin/$x"; printf '#!/bin/sh\nfor a in "$@"; do case "$a" in -c*|-N*) echo "%s: invalid option" >&2; exit 1;; esac; done\nexec busybox %s "$@"\n' $x $x > "$W/bin/$x"; chmod +x "$W/bin/$x"; done
rm -f "$W/bin/ps"; printf '#!/bin/sh\necho "  PID TTY          TIME CMD"\n' > "$W/bin/ps"; chmod +x "$W/bin/ps"
export PATH="$W/bin"
cp -r "$ROOT/public" "$W/app"
export TPWA_DATA="$W/data" TPWA_INITTAB="$W/inittab" TPWA_RUN="$W/run" TPWA_ARCH=armv7l TPWA_KVER=4.9.88
export TPWA_PKGS=http://127.0.0.1:8291 TPWA_GH=http://127.0.0.1:8291/gh
mkdir -p "$TPWA_DATA" "$TPWA_RUN"; echo "id:5:initdefault:" > "$TPWA_INITTAB"

/usr/bin/env PATH=/usr/bin:/bin $NODE test/fake/pkgs.js "$W" 8291 & PIDS="$PIDS $!"
/usr/bin/env PATH=/usr/bin:/bin MOCK=1 PORT=8292 MOCK_SMOKE=alarm MOCK_SMOKE_BAT=12 MOCK_PRESSURE=0.8 $NODE server.js >/dev/null & PIDS="$PIDS $!"
sleep 1.5
ST() { sh "$W/app/tailscale.sh" status; }
J() { ST | /usr/bin/env PATH=/usr/bin:/bin $NODE -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>{try{const j=JSON.parse(s);console.log(eval('j.'+process.argv[1]))}catch(e){console.log('ONGELDIG',e.message)}})" "$1"; }

echo "Tailscale: installeren en koppelen (Toon 2, kernel 4.9)"
sh "$W/app/tailscale.sh" install >/dev/null 2>&1
[ "$(cat $W/data/ts/target-version)" = 1.106.6 ] && ok "kernel 4.9 kiest de actuele versie (1.106.6)" || no "versiekeuze" "$(cat $W/data/ts/target-version)"
[ -x "$W/data/ts/bin/tailscaled" ] && ok "binaries geïnstalleerd en getest" || no "binaries" "$(cat $W/run/tpts.error 2>/dev/null)"
grep -q "^tpts:345:respawn:/bin/sh $W/data/ts/run.sh" "$W/inittab" && ok "respawn-regel in inittab" || no "inittab" "$(cat $W/inittab)"
grep -q -- "--tun=userspace-networking" "$W/data/ts/run.sh" && grep -q -- "--socket=$W/run/tailscaled.sock" "$W/data/ts/run.sh" && ok "run.sh: userspace-networking en juiste socket" || no "run.sh"
[ "$(J installed)" = true ] && ok "status: geldige JSON" || no "status JSON" "$(ST)"
waitfor '[ "$(J status.AuthURL)" = https://login.tailscale.com/a/fake123 ]' 15 && ok "inloglink beschikbaar voor de app" || no "inloglink" "$(ST)"
[ "$(cat $W/run/tpts.phase)" = inloggen ] && ok "fase: inloggen" || no "fase" "$(cat $W/run/tpts.phase)"
touch "$W/run/fakets/loggedin"
waitfor '[ "$(cat $W/run/tpts.phase 2>/dev/null)" = https-toestemming ]' 15 && ok "na inloggen: HTTPS-toestemming gevraagd" || no "https-fase" "$(cat $W/run/tpts.phase)"
[ "$(J enableUrl)" = "https://login.tailscale.com/f/serve?node=fake" ] && ok "toestemmingslink voor HTTPS in de status" || no "enableUrl" "$(ST)"
touch "$W/run/fakets/httpsok"
waitfor '[ "$(cat $W/run/tpts.phase 2>/dev/null)" = klaar ]' 15 && ok "klaar: https proxy naar :80 en /cgi-bin naar :8099" || no "klaar" "$(cat $W/run/tpts.phase) $(cat $W/run/tpts.error 2>/dev/null)"
grep -q '/cgi-bin proxy http://127.0.0.1:8099/cgi-bin' "$W/run/fakets/serve" && ok "serve: /cgi-bin gekoppeld" || no "serve cgi"
[ "$(J status.Self.DNSName)" = toon.tail1234.ts.net. ] && ok "naam van de Toon in de status" || no "dnsname"
sh "$W/app/tailscale.sh" relogin >/dev/null 2>&1; sleep 2
[ "$(J status.BackendState)" = NeedsLogin ] && ok "ander account: opnieuw inloggen" || no "relogin" "$(ST)"
sh "$W/app/tailscale.sh" remove >/dev/null 2>&1
! grep -q '^tpts:' "$W/inittab" && [ ! -e "$W/data/ts/bin" ] && ok "verwijderen: inittab en binaries weg" || no "verwijderen"
pkill -f "$W/run/tailscaled.sock" 2>/dev/null; rm -rf "$W/run"/*

echo "Tailscale: oude kernel (stock Toon 1, 2.6.36)"
TPWA_KVER=2.6.36 sh "$W/app/tailscale.sh" install >/dev/null 2>&1
[ "$(cat $W/data/ts/target-version)" = 1.80.3 ] && ok "kernel 2.6.36 kiest 1.80.3 (laatste met Go 1.23)" || no "versie oude kernel" "$(cat $W/data/ts/target-version)"
grep -q "tailscale_1.80.3_arm.tgz.sha256" "$W/pkgs.log" && ok "sha256 van 1.80.3 opgehaald" || no "sha256 1.80.3"
sh "$W/app/tailscale.sh" remove >/dev/null 2>&1; pkill -f "$W/run/tailscaled.sock" 2>/dev/null; rm -rf "$W/run"/*

echo "Tailscale: fouten"
TPWA_ARCH=x86_64 sh "$W/app/tailscale.sh" install >/dev/null 2>&1
grep -q "Onbekende processor" "$W/run/tpts.error" && [ "$(cat $W/run/tpts.phase)" = fout ] && ok "verkeerde processor: duidelijke fout" || no "arch-fout"
kill $(echo $PIDS | cut -d' ' -f1) 2>/dev/null; sleep 0.5
/usr/bin/env PATH=/usr/bin:/bin BAD_SHA=1 $NODE test/fake/pkgs.js "$W" 8291 & PIDS="$PIDS $!"; sleep 1
sh "$W/app/tailscale.sh" install >/dev/null 2>&1
grep -q "beschadigd" "$W/run/tpts.error" && [ ! -e "$W/data/ts/bin/tailscaled" ] && ok "verkeerde sha256: niets geïnstalleerd" || no "sha-fout" "$(cat $W/run/tpts.error)"
rm -rf "$W/run"/*

echo "App-diensten via BusyBox httpd (poort 8293)"
sed -i "s/updPort:[0-9]*/updPort:8293/" "$W/app/config.js"
echo d41d8cd98f00b204e9800998ecf8427e > "$W/data/token"   # md5 van niets (head -c faalde op de Toon) moet vervangen worden
TOON_LOCAL=http://127.0.0.1:8292/api sh "$W/app/update-server.sh" >/dev/null 2>&1
TOK=$(cat "$W/data/token"); C=http://127.0.0.1:8293/cgi-bin
echo "$TOK" | grep -qE '^[0-9a-f]{32}$' && [ "$TOK" != d41d8cd98f00b204e9800998ecf8427e ] && ok "token aangemaakt (32 hex, niet het md5 van niets)" || no "token" "$TOK"
[ "$(cat $W/app/tpwa.token)" = "$TOK" ] && ok "tpwa.token voor de app staat klaar" || no "tpwa.token"
curl -s "$C/bxt?op=ping" | grep -q '"ok":false' && ok "zonder token geweigerd" || no "zonder token"
curl -s "$C/bxt?op=ping&tok=$TOK" | grep -q pong && ok "met token: ping" || no "met token" "$(curl -s "$C/bxt?op=ping&tok=$TOK")"
curl -s "$C/cgi-bin/bxt?op=ping&tok=$TOK" | grep -q pong && ok "ook bereikbaar als /cgi-bin/cgi-bin/bxt (Tailscale serve)" || no "dubbel pad"
curl -s -H "Referer: https://kwaadaardig.example/x" "$C/bxt?op=ping&tok=$TOK" | grep -q "andere website" && ok "andere website (Referer) geweigerd" || no "referer"
curl -s -H "Referer: https://toon.tail1234.ts.net/pwa/" "$C/bxt?op=ping&tok=$TOK" | grep -q pong && ok "via Tailscale (ts.net) toegestaan" || no "ts.net referer"
curl -s "$C/bxt?op=RequestReboot&tok=$TOK" | grep -q "niet toegestaan" && ok "herstart niet mogelijk" || no "reboot"
curl -s "$C/bxt?op=AdjustTempOffset&offset=9&tok=$TOK" | grep -q "buiten" && ok "offset buiten bereik geweigerd" || no "offset"
curl -s "$C/ts?op=info&tok=$TOK" | grep -q '"kernel"' && ok "ts info" || no "ts info" "$(curl -s "$C/ts?op=info&tok=$TOK")"
curl -s "$C/ts?op=status&tok=$TOK" | /usr/bin/env PATH=/usr/bin:/bin $NODE -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>process.exit(JSON.parse(s).ok?0:1))" && ok "ts status is geldige JSON" || no "ts status JSON"
curl -s "$C/update?tok=fout" | grep -q denied && ok "update zonder token geweigerd" || no "update token"
curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:8293/notify.conf" | grep -q 404 && curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:8293/config.js" | grep -q 404 && ok "poort 8299 deelt de app-map niet" | sed 's/8299/8293/' || no "docroot"
sh -c 'while :; do sleep 1; done' & FAKEMON=$!; PIDS="$PIDS $FAKEMON"
echo "$FAKEMON" > "$TPWA_RUN/tpm.pid"
B=$(curl -s "$C/bxt?op=Boost&delta=100&min=15&tok=$TOK")
echo "$B" | grep -q '"target":' && ok "Boost: $(echo "$B" | sed 's/.*"target":\([0-9]*\).*/doel \1/')" || no "Boost" "$B"
curl -s "$C/bxt?op=BoostStatus&tok=$TOK" | grep -q '"active":true' && ok "BoostStatus actief" || no "BoostStatus"
curl -s "$C/bxt?op=BoostStop&tok=$TOK" >/dev/null; [ ! -f "$W/data/boost" ] && ok "BoostStop ruimt op" || no "BoostStop"
# Notify met accenten en een poging tot opdrachtinjectie via een nep-bxt
mkdir -p "$W/fb"; printf '#!/bin/sh\nfor a in "$@"; do echo "[$a]"; done\n' > "$W/fb/bxt"; chmod +x "$W/fb/bxt"
OUT=$(QUERY_STRING="op=Notify&text=Caf%C3%A9%20%C3%ABn%20%E2%82%AC%3B%20rm%20-rf%20%2F&tok=$TOK" BXT_BIN="$W/fb/bxt" DIR="$W/app" sh -c ". $W/data/www8099/cgi-bin/bxt" 2>&1)
echo "$OUT" | grep -q 'Café ën €; rm -rf /' && ok "bericht: accenten blijven, tekst blijft één argument" || no "notify" "$OUT"

echo "Monitor (toon-monitor.sh, één ronde tegen de mock)"
/usr/bin/env PATH=/usr/bin:/bin $NODE -e "require('http').createServer((q,r)=>{let b='';q.on('data',d=>b+=d).on('end',()=>{require('fs').appendFileSync('$W/ntfy.log',q.headers.title+': '+b+' [p'+q.headers.priority+']'+'\n');r.end('ok')})}).listen(8294)" & PIDS="$PIDS $!"; sleep 1
mkdir -p "$W/data"; echo 'NTFY_URL=http://127.0.0.1:8294/test' > "$W/data/notify.conf"
TOON_URL=http://127.0.0.1:8292/api MAXLOOPS=1 SLEEP=0 LOG=$W/climate.log PERS=$W/climate.pers ST=$W/tpm PID=$W/tpm.pid BOILERVALUES=$W/geen sh "$W/app/toon-monitor.sh" >/dev/null 2>&1
grep -q "ROOKMELDER: ALARM" "$W/ntfy.log" && ok "melding bij rookalarm" || no "rookalarm" "$(cat $W/ntfy.log 2>/dev/null)"
grep -q "geeft alarm! \[p5\]" "$W/ntfy.log" && ok "rookalarm met hoogste prioriteit" || no "prioriteit" "$(cat $W/ntfy.log)"
grep -q "batterij bijna leeg" "$W/ntfy.log" && ok "melding bij lege rookmelderbatterij (12%)" || no "batterij"
grep -q "CV-druk laag" "$W/ntfy.log" && ok "melding bij lage CV-druk (0,8 bar)" || no "cv-druk"
[ -s "$W/climate.log" ] && ok "klimaatlog geschreven" || no "climate.log"
echo "$(( $(date +%s) - 10 )) 2050 100 1950 1 1" > "$W/data/boost"
TOON_URL=http://127.0.0.1:8292/api MAXLOOPS=1 SLEEP=0 LOG=$W/climate.log PERS=$W/climate.pers ST=$W/tpm PID=$W/tpm.pid BOILERVALUES=$W/geen sh "$W/app/toon-monitor.sh" >/dev/null 2>&1
[ ! -f "$W/data/boost" ] && ok "verlopen Boost opgeruimd" || no "boost-afloop"

echo "App-diensten via tpwa-httpd (Toon zonder busybox httpd)"
GO=$(PATH=/usr/local/go/bin:/usr/bin:/bin command -v go)
if [ -n "$GO" ]; then
  (cd "$ROOT/tools/tpwa-httpd" && /usr/bin/env PATH=/usr/local/go/bin:/usr/bin:/bin HOME=/tmp GOCACHE=/tmp/gocache CGO_ENABLED=0 "$GO" build -o "$W/tpwa-httpd" . ) 2>&1 | tail -n 3
  TPWA_HTTPD="$W/tpwa-httpd" TOON_LOCAL=http://127.0.0.1:8292/api sh "$W/app/update-server.sh" | grep -q "werken" && ok "update-server start tpwa-httpd en controleert hem" || no "tpwa-httpd start" "$(cat $TPWA_RUN/toon-pwa-server.log)"
  busybox ps | grep -q "[t]pwa-httpd -p 8293" && ! busybox ps | grep -q "[b]usybox httpd -p 8293" && ok "oude busybox httpd gestopt, tpwa-httpd draait" || no "proces" "$(busybox ps | grep httpd)"
  curl -s "$C/bxt?op=ping&tok=$TOK" | grep -q pong && ok "tpwa-httpd: CGI met token" || no "tpwa ping"
  curl -s "$C/cgi-bin/ts?op=info&tok=$TOK" | grep -q '"kernel"' && ok "tpwa-httpd: /cgi-bin/cgi-bin/ (Tailscale serve)" || no "tpwa dubbel pad"
  curl -s -H "Referer: https://kwaadaardig.example/x" "$C/bxt?op=ping&tok=$TOK" | grep -q "andere website" && ok "tpwa-httpd: Referer gaat door naar de controle" || no "tpwa referer"
  [ "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8293/config.js)$(curl -s -o /dev/null -w '%{http_code}' "$C/..%2f..%2fapp%2fconfig.js")$(curl -s -o /dev/null -w '%{http_code}' -X POST "$C/bxt")" = 404404405 ] && ok "tpwa-httpd: geen bestanden, geen padtrucs, alleen GET" || no "tpwa afscherming"
  TPWA_HTTPD="$W/tpwa-httpd" TOON_LOCAL=http://127.0.0.1:8292/api sh "$W/app/update-server.sh" >/dev/null; [ "$(busybox ps | grep -c "[t]pwa-httpd -p 8293")" = 1 ] && ok "opnieuw starten: één instantie" || no "dubbel" "$(busybox ps | grep tpwa)"
else echo "  -  go niet gevonden, tpwa-httpd overgeslagen"; fi
[ -f "$ROOT/public/bin/tpwa-httpd-arm" ] && (cd "$ROOT/public/bin" && sha256sum -c tpwa-httpd-arm.sha256 >/dev/null) && ok "bin/tpwa-httpd-arm aanwezig, sha256 klopt" || no "arm-binary"

echo "HomeWizard P1 (cgi-bin/hw en monitor)"
JS() { /usr/bin/env PATH=/usr/bin:/bin $NODE -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>{try{const j=JSON.parse(s);console.log(eval(process.argv[1]))}catch(e){console.log('ONGELDIG',e.message,s.slice(0,200))}})" "$1"; }
HWQ() { curl -s "$C/hw?$1&tok=$TOK"; }
HWQ op=get | grep -q '"on":false' && ok "hw: standaard uit" || no "hw get" "$(HWQ op=get)"
HWQ op=usage | grep -q "staat uit" && ok "hw: usage geweigerd zolang uit" || no "hw usage uit"
for q in "on=2" "on=1&ip=a%3Breboot" "on=1&ip=" "on=1&ip=127.0.0.1:9"; do HWQ "op=set&$q" | grep -q '"ok":false' || no "hw set weigert $q" "$(HWQ "op=set&$q")"; done; ok "hw: set weigert foute waarden en een adres zonder P1-meter"
touch "$W/HW_OFF"; HWQ "op=set&on=1&ip=127.0.0.1:8291" | grep -q "Lokale API" && ok "hw: duidelijke melding als de lokale API uit staat" || no "hw api uit" "$(HWQ "op=set&on=1&ip=127.0.0.1:8291")"; rm -f "$W/HW_OFF"
HWQ "op=set&on=1&ip=127.0.0.1:8291" | grep -q '"on":true' && grep -q '^HW_ON=1' "$TPWA_DATA/hw.conf" && ok "hw: aanzetten na test" || no "hw aan" "$(HWQ "op=set&on=1&ip=127.0.0.1:8291")"
U=$(HWQ op=usage)
[ "$(echo "$U" | JS 'j.powerUsage.meterReadingLow+" "+j.powerUsage.meterReading+" "+j.powerUsage.value+" "+j.powerProduction.value+" "+j.powerProduction.meterReading+" "+j.gasUsage.meterReading')" = "1000000 2000000 0 250 3250 1234567" ] && ok "hw: usage in Toon-vorm (t1=laag, Wh, dm³, teruglevering)" || no "hw usage" "$U"
echo 4321 > "$W/HW_EXT"; rm -f "$TPWA_RUN/tpwa-hw/now"; [ "$(HWQ op=usage | JS j.gasUsage.meterReading)" = 4321123 ] && ok "hw: gas uit 'external' (nieuwere firmware)" || no "hw gas external" "$(HWQ op=usage)"; rm -f "$W/HW_EXT" "$TPWA_RUN/tpwa-hw/now"
# monitor bouwt geschiedenis op; daarna vragen de grafieken hcb_rrd-vorm
H0=$(( $(date +%s) / 3600 * 3600 )); mkdir -p "$TPWA_DATA/hw"
for i in 30 29 28 27 26 25 24 3 2 1; do t=$(( H0 - i * 3600 )); k=$(( 1000 + (30 - i) )); echo "$t,$(( k * 1000 )),$(( 2 * k * 1000 )),1500,3250,$(( 1234000 + (30 - i) * 100 )),300" >> "$TPWA_DATA/hw/hour.csv"; done
echo 1031 > "$W/HW_KWH"
TOON_URL=http://127.0.0.1:8292/api MAXLOOPS=1 SLEEP=0 LOG=$W/climate.log PERS=$W/climate.pers ST=$W/tpm3 PID=$W/tpm3.pid BOILERVALUES=$W/geen sh "$W/app/toon-monitor.sh" >/dev/null 2>&1
[ -s "$TPWA_RUN/tpwa-hw/now" ] && [ -s "$TPWA_DATA/hw/5min.csv" ] && [ "$(tail -n 1 "$TPWA_DATA/hw/hour.csv" | cut -d, -f1)" = "$H0" ] && [ -s "$TPWA_DATA/hw/day0" ] && ok "monitor: HomeWizard elke ronde, per 5 minuten en per uur opgeslagen" || no "monitor hw" "$(ls -la $TPWA_DATA/hw; tail -n 2 $TPWA_DATA/hw/hour.csv)"
R=$(HWQ "op=rrd&loggerName=elec_quantity_lt&rra=5yrhours&from=$(( H0 - 4 * 3600 ))")
[ "$(echo "$R" | JS 'Object.keys(j.data).length+" "+Object.values(j.data).pop()')" = "5 1031000" ] && ok "hw: rrd uurwaarden, lopend uur met de stand van nu" || no "hw rrd uur" "$R"
R=$(HWQ "op=rrd&loggerName=elec_quantity_nt&rra=10yrdays&from=0"); echo "$R" | JS 'Object.keys(j.data).every(k=>k%86400==0)' | grep -q true && ok "hw: rrd dagwaarden op 00:00 UTC" || no "hw rrd dag" "$R"
[ "$(HWQ "op=rrd&loggerName=elec_produ_flow&rra=5min&from=0" | JS 'Object.values(j.data).pop()')" = 250 ] && ok "hw: teruglevering nu uit negatief vermogen" || no "hw flow" "$(HWQ "op=rrd&loggerName=elec_produ_flow&rra=5min&from=0")"
[ "$(HWQ "op=rrd&loggerName=elec_solar_flow&rra=5min&from=0" | JS 'Object.keys(j.data).length')" = 0 ] && ok "hw: zonnepanelen niet uit de meetadapter (leeg)" || no "hw solar"
HWQ "op=rrd&loggerName=gas_quantity&rra=5yrhours&from=a" | grep -q '"ok":false' && ok "hw: rrd weigert foute from" || no "hw from"
HWQ "op=set&on=0&ip=127.0.0.1:8291" | grep -q '"on":false' && ok "hw: uitzetten" || no "hw uit"
rm -f "$W/HW_KWH"

echo "HomeWizard: injectie van code, geschiedenis overnemen, sockets, watermeter"
HWQ "op=set&on=1&ip=127.0.0.1:8291%0A%24(touch%20$W/gehackt)" | grep -q '"ok":false' && ! grep -q gehackt "$TPWA_DATA/hw.conf" && ok "regeleinde in een parameter omzeilt de controle niet (hw)" || no "newline-injectie hw" "$(cat $TPWA_DATA/hw.conf)"
rm -rf "$TPWA_DATA/hw" "$TPWA_RUN/tpwa-hw"; echo 7500 > "$W/HW_KWH"; echo 7587 > "$W/HW_T2"
HWQ "op=import" | grep -q "eerst HomeWizard" && ok "import: alleen met HomeWizard aan" || no "import uit"
HWQ "op=set&on=1&ip=127.0.0.1:8291" >/dev/null; I=$(HWQ op=import)
[ "$(echo "$I" | JS 'j.ok&&j.rows>1500')" = true ] && ok "import: jaren dagstanden en 35 dagen uurstanden van de Toon" || no "import" "$I"
awk -F, 'NR>1&&$1<=p{exit 1} {p=$1}' "$TPWA_DATA/hw/hour.csv" && [ "$(awk -F, 'NF!=7' "$TPWA_DATA/hw/hour.csv" | wc -l)" = 0 ] && ok "import: oplopend, zonder dubbele tijden, 7 kolommen" || no "import volgorde" "$(head -3 $TPWA_DATA/hw/hour.csv)"
[ "$(HWQ "op=rrd&loggerName=gas_quantity&rra=10yrdays&from=$(( $(date +%s) - 86400*400 ))" | JS 'Object.keys(j.data).length>390')" = true ] && ok "grafiek per dag/maand/jaar heeft meteen historie" || no "rrd na import"
HWQ op=import | grep -q "Geen oudere" && ok "import: tweede keer doet niets dubbel" || no "import dubbel" "$(HWQ op=import)"
rm -rf "$TPWA_DATA/hw" "$TPWA_RUN/tpwa-hw"; echo 100 > "$W/HW_KWH"; echo 200 > "$W/HW_T2"
HWQ op=import | grep -q "sluiten niet aan" && [ ! -s "$TPWA_DATA/hw/hour.csv" ] && ok "import: andere meter geweigerd" || no "import andere meter" "$(HWQ op=import)"
rm -f "$W/HW_KWH" "$W/HW_T2"
HWQ "op=inject&on=1" | grep -q "alleen op een Toon 2" && ok "inject: geweigerd als het geen Toon 2 is" || no "inject model" "$(HWQ "op=inject&on=1")"
HWQ "op=dev_add&ip=127.0.0.1:8296&name=Lamp%20caf%C3%A9%2C%22x" | grep -q HWE-SKT && HWQ "op=dev_add&ip=127.0.0.1:8297&name=" | grep -q HWE-WTR && ok "socket en watermeter toevoegen" || no "dev_add" "$(HWQ "op=dev_add&ip=127.0.0.1:8296&name=x")"
[ "$(HWQ op=devs | JS 'j.devs.map(d=>[d.type,d.name,d.ok,d.on,d.w,d.m3].join("|")).join(";")')" = "HWE-SKT|Lamp café  x|true|true|45.6|;HWE-WTR|Watermeter|true|false||123.456" ] && ok "devs: stand, vermogen en waterstand; naam veilig opgeslagen" || no "devs" "$(HWQ op=devs)"
HWQ "op=switch&ip=127.0.0.1:8296&on=0" | grep -q '"on":false' && [ "$(HWQ op=devs | JS 'j.devs[0].on')" = false ] && ok "socket schakelen" || no "switch"
HWQ "op=switch&ip=127.0.0.1:8291&on=0" | grep -q "Onbekende" && ok "schakelen alleen voor toegevoegde sockets" || no "switch vreemd"
HWQ "op=switch&ip=127.0.0.1:8296&on=1" >/dev/null; curl -s http://127.0.0.1:8296/lock >/dev/null; HWQ "op=switch&ip=127.0.0.1:8296&on=0" | grep -q "vergrendeld" && ok "vergrendelde socket: duidelijke melding" || no "lock"
HWQ "op=set&on=0&ip=127.0.0.1:8291" >/dev/null
MONX() { env "$@" TOON_URL=http://127.0.0.1:8292/api TPWA_NOWATCH=1 SLEEP=0 LOG=$W/climate.log PERS=$W/climate.pers BOILERVALUES=$W/geen sh "$W/app/toon-monitor.sh" >/dev/null 2>&1; }
MONX MAXLOOPS=1 ST=$W/tpm5 PID=$W/tpm5.pid
[ "$(HWQ "op=rrd&loggerName=water_quantity&rra=10yrhours&from=0" | JS 'Object.values(j.data).pop()')" = 123456 ] && [ "$(HWQ "op=rrd&loggerName=water_flow&rra=5min&from=0" | JS 'Object.values(j.data).pop()')" = 7.2 ] && ok "watermeter: stand in liter en stroom in de grafiek, ook zonder P1" || no "water rrd" "$(ls $TPWA_DATA/hw; HWQ "op=rrd&loggerName=water_quantity&rra=10yrhours&from=0")"
HWQ "op=dev_del&ip=127.0.0.1:8297" | grep -q true && [ "$(HWQ op=devs | JS j.devs.length)" = 1 ] && ok "apparaat verwijderen" || no "dev_del"

echo "BoxTalk lezen, sensoren, kosten, updates"
printf '#!/bin/sh\necho "$*" >> "%s/bxt.log"\ncase "$*" in *"-r -w -1"*) case "$*" in *thermostatInfo*) echo "<thermostatInfo><errorFound>255</errorFound><hasBoilerFault>$(cat %s/bf 2>/dev/null || echo 0)</hasBoilerFault><boilerModuleConnected>1</boilerModuleConnected></thermostatInfo>";; *) echo "<dhwEnabled>1</dhwEnabled><dhwSetpoint>60</dhwSetpoint>";; esac;; esac\nexit 0\n' "$W" "$W" > "$W/fb/bxt2"; chmod +x "$W/fb/bxt2"
cgi() { n=$1; shift; env "$@" sh -c ". $TPWA_DATA/www8099/cgi-bin/$n" | sed 1,4d; }
cgi bxt QUERY_STRING="op=GetDhwSettings&tok=$TOK" BXT_BIN="$W/fb/bxt2" | grep -q '"ok":true.*dhwSetpoint>60' && ok "bxt lezen wacht op het antwoord (-c … -r -w -1)" || no "bxt lezen" "$(cgi bxt QUERY_STRING="op=GetDhwSettings&tok=$TOK" BXT_BIN="$W/fb/bxt2")"
cgi bxt QUERY_STRING="op=GetDataSet&name=thermostatInfo&tok=$TOK" BXT_BIN="$W/fb/bxt2" | grep -q hasBoilerFault && cgi bxt QUERY_STRING="op=GetDataSet&name=anders&tok=$TOK" BXT_BIN="$W/fb/bxt2" | grep -q "niet toegestaan" && ok "GetDataSet: alleen de vaste datasets" || no "dataset"
printf '#!/bin/sh\nexit 0\n' > "$W/fb/bxt3"; chmod +x "$W/fb/bxt3"; cgi bxt QUERY_STRING="op=GetChSettings&tok=$TOK" BXT_BIN="$W/fb/bxt3" | grep -q '"ok":false.*geen antwoord' && ok "bxt zonder antwoord geeft een fout, geen lege instellingen" || no "bxt leeg"
rm -rf "$W/tpm6"; MONX MAXLOOPS=1 ST=$W/tpm6 PID=$W/tpm6.pid BXT_BIN=$W/fb/bxt2; echo 1 > "$W/bf"; : > "$TPWA_DATA/notify.log"; MONX MAXLOOPS=1 ST=$W/tpm6 PID=$W/tpm6.pid BXT_BIN=$W/fb/bxt2
grep -q "ketelstoring" "$TPWA_DATA/notify.log" && ok "ketelstoring gemeld via hasBoilerFault (ook bij code 255)" || no "ketelstoring" "$(cat $TPWA_DATA/notify.log)"
mkdir -p "$W/root0/sys/bus/i2c/devices/3-0043" "$W/root0/sys/bus/i2c/devices/3-0029/iio:device1"; echo 25000 > "$W/root0/sys/bus/i2c/devices/3-0043/temp"; echo 38000 > "$W/root0/sys/bus/i2c/devices/3-0043/humidity"; echo 77 > "$W/root0/sys/bus/i2c/devices/3-0029/iio:device1/in_intensity_ir_raw"
S1=$(cgi ts QUERY_STRING="op=sensors&tok=$TOK" TPWA_ROOT="$W/root0" TOON_LOCAL=http://127.0.0.1:8292/api)
[ "$(echo "$S1" | JS 'j.ok&&j.humidity>45&&j.humidity<60&&j.intensity===77&&j.eco2===null')" = true ] && ok "sensoren zonder tsc: luchtvochtigheid omgerekend naar kamertemperatuur" || no "sensors" "$S1"
AQ() { curl -s "$C/app?$1&tok=$TOK"; }
AQ "op=tarief_set&n=0,28&l=0.26&g=1.35&rn=0.05&rl=0.05&v=1.10" | grep -q true && [ "$(AQ op=tarief_get | JS 'j.p.join("|")')" = "0.28|0.26|1.35|0.05|0.05|1.1" ] && AQ "op=tarief_set&n=99" | grep -q '"ok":false' && ok "tarieven opslaan en teruglezen (ook met komma)" || no "tarief" "$(AQ op=tarief_get)"
AQ "op=notify_set&url=https%3A%2F%2Fntfy.sh%2Fabcdefgh%0A%24(touch%20$W/gehackt2)" | grep -q '"ok":false' && [ ! -e "$W/gehackt" ] && [ ! -e "$W/gehackt2" ] && ok "regeleinde in een parameter omzeilt de controle niet (meldingen)" || no "newline-injectie notify"
eval "$(grep '^nwr()' "$ROOT/public/update.sh")"; nwr v3.10.0 v3.9.9 && ! nwr v3.4.0 v3.5.0 && ! nwr v3.5.0 v3.5.0 && nwr v4 v3.9 && ok "update: alleen naar een nieuwere versie, nooit terug" || no "versievergelijking"
# echte statusuitvoer van Tailscale: CapMap (genest) staat vóór KeyExpiry
K=$(echo '{"Self":{"HostName":"toon","DNSName":"toon.x.ts.net.","CapMap":{"https":null,"x":[{"a":1}]},"KeyExpiry":"2027-01-02T03:04:05Z"},"Peer":null}' | sed -n 's/.*"KeyExpiry": *"\([0-9T:-]*\)[^"]*".*/\1/p'); [ "$K" = 2027-01-02T03:04:05 ] && grep -q 's/.\*"KeyExpiry": \*"' "$ROOT/public/toon-monitor.sh" && ok "key expiry gelezen uit echte Tailscale-status" || no "key expiry" "$K"
# instellingen gelden zonder herstart van de bewaking, en een nieuwe versie wordt vanzelf geladen
printf 'NTFY_URL="http://127.0.0.1:8291/live-een"\n' > "$TPWA_DATA/notify.conf"; rm -rf "$W/tpm7"
( MONX MAXLOOPS=4 SLEEP=2 ST=$W/tpm7 PID=$W/tpm7.pid ) & sleep 1; printf 'NTFY_URL="http://127.0.0.1:8291/live-twee"\nLOW_TEMP=2500\n' > "$TPWA_DATA/notify.conf"; wait $!
grep -q "live-een" "$W/pkgs.log" && grep -q "live-twee" "$W/pkgs.log" && grep -q "Toon: koud" "$TPWA_DATA/notify.log" && ok "bewaking leest de instellingen elke ronde opnieuw" || no "live conf" "$(tail -3 $W/pkgs.log)"
grep -q "ROOKMELDER" "$TPWA_DATA/notify.log" && ok "rookalarm gemeld" || no "rookalarm"
rm -f "$TPWA_DATA/notify.conf"

echo "App-dienst: ToonStore, meldingen, logboek (cgi-bin/app)"
R="$W/root"; export TPWA_ROOT="$R"
mkdir -p "$R/qmf/qml/apps/boilerstatus-1.0.0" "$R/qmf/qml/apps/toonstore-5.2.3" "$R/var/lib/opkg/info" "$W/fakeroot/usr/bin"
echo 1.0.0 > "$R/qmf/qml/apps/boilerstatus-1.0.0/version.txt"; echo 5.2.3 > "$R/qmf/qml/apps/toonstore-5.2.3/version.txt"
ln -s "$R/qmf/qml/apps/boilerstatus-1.0.0" "$R/qmf/qml/apps/boilerstatus"; ln -s "$R/qmf/qml/apps/toonstore-5.2.3" "$R/qmf/qml/apps/toonstore"
printf 'Package: base-nxt-eneco\nVersion: 6.4.5-20260101\n' > "$R/var/lib/opkg/info/base-nxt-eneco.control"
cp test/ToonRepo.xml "$TPWA_RUN/tpwa-repo.xml"
pkill -f "httpd -p 8293" 2>/dev/null; sleep 0.3; TOON_LOCAL=http://127.0.0.1:8292/api sh "$W/app/update-server.sh" >/dev/null 2>&1; sleep 0.3
A() { curl -s "$C/app?$1&tok=$TOK"; }
[ "$(A op=apps | JS 'j.firmware+" "+j.nxt+" "+j.apps.map(a=>a.folder+"="+a.version).sort().join(",")')" = "6.4.5 true boilerstatus=1.0.0,toonstore=5.2.3" ] && ok "apps: geïnstalleerde apps, firmware zonder bouwnummer, Toon 2" || no "apps" "$(A op=apps)"
[ "$(A op=repo | JS '(j.xml.match(/<app>/g)||[]).length>=50')" = true ] && ok "repo: ToonRepo.xml als JSON (uit cache)" || no "repo" "$(A op=repo | JS '(j.xml.match(/<app>/g)||[]).length')"
A "op=apply&install=boilerstatus-2.0.4" | grep -q "tsc-script" && ok "apply weigert als tsc niet draait" || no "apply zonder tsc" "$(A "op=apply&install=boilerstatus-2.0.4")"
cp "$(command -v busybox)" "$W/fakeroot/usr/bin/tsc" 2>/dev/null; printf '#!/bin/sh\nwhile :; do sleep 1; done\n' > "$W/fakeroot/usr/bin/tsc"; chmod +x "$W/fakeroot/usr/bin/tsc"
sh "$W/fakeroot/usr/bin/tsc" & PIDS="$PIDS $!"; sleep 0.3
for q in "install=a%3Breboot-1" "install=a-1,b-1,c-1,d-1" "remove=toonstore" "remove=..%2Fetc" "install="; do
  A "op=apply&$q" | grep -q '"ok":false' || no "apply weigert $q" "$(A "op=apply&$q")"; done; ok "apply weigert ongeldige namen, meer dan 3, ToonStore verwijderen, padtrucs"
A "op=apply&install=boilerstatus-2.0.4,toonwater-1.2&remove=freetoon" | grep -q '"ok":true' && [ "$(cat $TPWA_RUN/packages_to_install.txt)" = "boilerstatus-2.0.4 toonwater-1.2" ] && [ "$(cat $TPWA_RUN/packages_to_delete.txt)" = "freetoon-0 " ] && [ "$(cat $TPWA_RUN/tsc.command)" = toonstore ] && ok "apply: opdracht voor tsc zoals de ToonStore die schrijft" || no "apply" "$(cat $TPWA_RUN/packages_to_install.txt $TPWA_RUN/packages_to_delete.txt $TPWA_RUN/tsc.command 2>&1)"
[ "$(A op=apps | JS j.busy)" = true ] && A "op=apply&install=x-1" | grep -q "loopt al" && ok "tweede opdracht wacht tot tsc klaar is" || no "busy"
rm -f "$TPWA_RUN"/packages_to_* "$TPWA_RUN/tsc.command"
A "op=notify_set&url=https%3A%2F%2Fntfy.sh%2Ftoon-abc123def456&LOW_TEMP=700&DROP=200&LOW_PRESSURE=0.9&LOW_BATTERY=25&NOTIFY_WEEKLY=0" | grep -q '"ok":true' && ok "notify_set" || no "notify_set" "$(A "op=notify_set&url=https%3A%2F%2Fntfy.sh%2Ftoon-abc123def456")"
( . "$TPWA_DATA/notify.conf"; [ "$NTFY_URL" = https://ntfy.sh/toon-abc123def456 ] && [ "$LOW_TEMP" = 700 ] && [ "$NOTIFY_WEEKLY" = 0 ] && [ "$NOTIFY_SMOKE" = 1 ] ) && ok "notify.conf is geldig shell-bestand voor de monitor" || no "notify.conf" "$(cat $TPWA_DATA/notify.conf)"
[ "$(stat -c %a "$TPWA_DATA/notify.conf")" = 600 ] && ok "notify.conf alleen leesbaar voor root" || no "rechten notify.conf"
[ "$(A op=notify_get | JS 'j.url+" "+j.LOW_PRESSURE+" "+j.NOTIFY_WEEKLY+" "+j.NOTIFY_SMOKE')" = "https://ntfy.sh/toon-abc123def456 0.9 0 1" ] && ok "notify_get leest het terug" || no "notify_get" "$(A op=notify_get)"
for q in 'url=https%3A%2F%2Fntfy.sh%2Fa%22%24(reboot)x' 'url=https%3A%2F%2Fx%60id%60.sh%2Fabcdefg' 'LOW_PRESSURE=1%3Breboot' 'LOW_TEMP=1e9' 'DROP=%24(id)'; do
  A "op=notify_set&$q" | grep -q '"ok":false' || no "notify_set weigert $q" "$(A "op=notify_set&$q")"; done
grep -q 'toon-abc123def456' "$TPWA_DATA/notify.conf" && ok "notify_set weigert code-injectie en laat de instellingen staan" || no "notify na fouten"
echo "2026-12-20 10:00:00 Toon: test" > "$TPWA_DATA/notify.log"; echo "tsc regel" > "$TPWA_RUN/tpts.log"
[ "$(A op=logs | JS 'j.meldingen.includes("Toon: test")&&j.tailscale.includes("tsc regel")')" = true ] && ok "logboek: geldige JSON met meldingen en Tailscale" || no "logs" "$(A op=logs | head -c 300)"
A op=reboot | grep -q "niet toegestaan" && ok "onbekende opdracht geweigerd" || no "app onbekende op"

echo "Installatie in /mnt/data en herstel (TPWA_ROOT)"
mkdir -p "$R/qmf/www/mob" "$R/qmf/www/anders"; echo "window.CFG={repo:'oud/oud',updPort:8293};" > "$R/qmf/www/mob/config.js"; echo 'NTFY_URL="https://ntfy.sh/oud"' > "$R/qmf/www/mob/notify.conf"; touch "$R/qmf/www/mob/cgi-common.sh" "$R/qmf/www/mob/toon-monitor.sh" "$R/qmf/www/anders/index.html"
rm -f "$TPWA_DATA/notify.conf"; rm -rf "$R/qmf/qml/apps"/toonopafstand*
pkill -f "httpd -p 8293" 2>/dev/null
INST=$(TPWA_REPO=x/x sh "$W/app/install.sh" "$W/app" 2>&1)
[ -f "$TPWA_DATA/app/index.html" ] && [ -f "$TPWA_DATA/app/reinstall.sh" ] && ok "install.sh: app staat in /mnt/data/toon-pwa/app" || no "install" "$INST"
[ "$(readlink "$R/qmf/www/mob")" = "$TPWA_DATA/app" ] && [ ! -e "$R/qmf/www/pwa" ] && [ -f "$R/qmf/www/anders/index.html" ] && ok "bestaande map /qmf/www/mob herkend: wijst nu naar de app, adres blijft /mob/" || no "symlink" "$(ls -la $R/qmf/www)"
grep -q "oud/oud" "$TPWA_DATA/app/config.js" && grep -q "ntfy.sh/oud" "$TPWA_DATA/notify.conf" && ok "instellingen uit de oude installatie meegenomen" || no "migratie"
[ -L "$R/qmf/qml/apps/toonopafstand" ] && [ -f "$R/qmf/qml/apps/toonopafstand/ToonopafstandApp.qml" ] && ok "Toon-app (tegel) geïnstalleerd met symlink zoals de ToonStore" || no "toon-app" "$(ls $R/qmf/qml/apps)"
grep -q "^tpwa:345:once:/bin/sh $TPWA_DATA/app/boot-update.sh" "$TPWA_INITTAB" && ok "opstartregel in inittab" || no "inittab tpwa" "$(cat $TPWA_INITTAB)"
waitfor 'curl -s "$C/bxt?op=ping&tok=$(cat $TPWA_DATA/token)" | grep -q pong' 5 && ok "app-diensten draaien vanuit /mnt/data" || no "diensten na install"
grep -q '"version":' "$TPWA_DATA/tile.json" && ! grep -q "/pwa/" "$TPWA_DATA/tile.json" && ok "tile.json voor de tegel geschreven (met /mob/)" || no "tile.json" "$(cat $TPWA_DATA/tile.json)"
sh "$TPWA_DATA/app/reinstall.sh"; sh "$TPWA_DATA/app/reinstall.sh"
[ "$(grep -c '^tpwa:' $TPWA_INITTAB)" = 1 ] && [ "$(ls -d $R/qmf/qml/apps/toonopafstand* | wc -l)" = 2 ] && ok "reinstall.sh is herhaalbaar (geen dubbele regels of mappen)" || no "idempotent" "$(cat $TPWA_INITTAB; ls $R/qmf/qml/apps)"
rm -f "$R/qmf/www/mob"; sed -i '/^tpwa:/d' "$TPWA_INITTAB"; rm -rf "$R/qmf/qml/apps"/toonopafstand*
TPWA_DATA=$TPWA_DATA sh "$TPWA_DATA/app/toon-app/toonopafstand.sh"
[ -L "$R/qmf/www/mob" ] && grep -q '^tpwa:' "$TPWA_INITTAB" && ok "na 'firmware-update': de tegel (toonopafstand.sh via tsc) herstelt alles" || no "herstel" "$(ls -la $R/qmf/www; cat $TPWA_INITTAB)"
cmp -s "$ROOT/public/install.sh" "$ROOT/public/toon-app/install.sh" && ok "toon-app/install.sh is gelijk aan install.sh" || no "install.sh kopie verschilt"
sleep 100 & OLDM=$!; PIDS="$PIDS $OLDM"; kill $(cat "$TPWA_RUN/tpm.pid") 2>/dev/null; ( exec -a x sh -c "while :; do sleep 1; done # $TPWA_DATA/app/toon-monitor.sh" ) & OLDM=$!; PIDS="$PIDS $OLDM"
echo $OLDM > "$TPWA_RUN/tpm.pid"; echo v3.4.0 > "$TPWA_RUN/tpm.ver"; TPWA_NOWATCH=1 sh "$TPWA_DATA/app/reinstall.sh"; sleep 1
[ "$(cat $TPWA_RUN/tpm.pid)" != "$OLDM" ] && [ "$(cat $TPWA_RUN/tpm.ver)" = "$(cat $TPWA_DATA/app/version.txt)" ] && ! kill -0 $OLDM 2>/dev/null && ok "na een update: oude bewaking gestopt, nieuwe draait" || no "bewaking vervangen" "$(cat $TPWA_RUN/tpm.pid $TPWA_RUN/tpm.ver; tail -5 $TPWA_RUN/toon-pwa-reinstall.log)"
# doorgeven aan de Toon zelf (nep-bxt), Toon 2
HWR2() { env QUERY_STRING="$1&tok=$(cat $TPWA_DATA/token)" BXT_BIN="$W/fb/bxt2" sh -c ". $TPWA_DATA/www8099/cgi-bin/hw" | sed 1,4d; }
HWR2 "op=set&on=1&ip=127.0.0.1:8291" >/dev/null; : > "$W/bxt.log"; HWR2 "op=inject&on=1" | grep -q '"inject":true' && [ "$(grep -c -- '^-N -u ' "$W/bxt.log")" = 7 ] && grep -q -- "-u 22e94ca9-35bf-443c-aa45-ed540403a53a -s ElectricityQuantityMeter -a CurrentElectricityQuantity -v 1000000 -w 0 -c" "$W/bxt.log" && grep -q -- "-u ce64d6ee-cb30-405f-ae14-337abcf9ffd9 -s ElectricityFlowMeter -a CurrentElectricityFlow -v 250" "$W/bxt.log" && ok "inject: 7 meterwaarden via BoxTalk, zelfde opdracht als Toon MQTT" || no "inject" "$(cat $W/bxt.log)"
echo oud > "$TPWA_DATA/hw/injected.merk"; touch -d "2020-01-01" "$TPWA_DATA/hw/injected"; rm -f "$TPWA_RUN/tpwa-hw/now"; HWR2 "op=inject&on=1" >/dev/null; [ "$(date -r "$TPWA_DATA/hw/injected" +%Y)" = 2020 ] && [ -s "$TPWA_RUN/tpwa-hw/injected" ] && ok "inject: tweede keer binnen een kwartier alleen in RAM, niet op flash" || no "inject flash"; rm -f "$TPWA_DATA/hw/injected.merk"
echo 900 > "$W/HW_KWH"; rm -f "$TPWA_RUN/tpwa-hw/now"; HWR2 "op=inject&on=1" | grep -q '"ok":false' && ok "inject: teller mag nooit teruglopen" || no "inject terug"; rm -f "$W/HW_KWH" "$TPWA_RUN/tpwa-hw/now"
: > "$W/bxt.log"; HWR2 "op=set&on=0&ip=127.0.0.1:8291" >/dev/null; [ "$(grep -c 'CurrentElectricityFlow -v 0 ' "$W/bxt.log")" = 2 ] && grep -q '^HW_INJ=0' "$TPWA_DATA/hw.conf" && ok "uitzetten: vermogen op de Toon naar 0, doorgeven stopt" || no "inject stop" "$(cat $W/bxt.log)"
unset TPWA_ROOT

echo "Monitor: meldingsschakelaars, weekoverzicht, logboek"
printf 'NTFY_URL="http://127.0.0.1:8291/ntfy-test1"\nNOTIFY_SMOKE=0\n' > "$TPWA_DATA/notify.conf"; rm -rf "$W/tpm2" "$TPWA_DATA/notify.log"
TPWA_FORCE=weekly TOON_URL=http://127.0.0.1:8292/api MAXLOOPS=1 SLEEP=0 LOG=$W/climate.log PERS=$W/climate.pers ST=$W/tpm2 PID=$W/tpm2.pid BOILERVALUES=$W/geen sh "$TPWA_DATA/app/toon-monitor.sh" >/dev/null 2>&1
grep -q "weekoverzicht" "$TPWA_DATA/notify.log" && grep -q "Gas: .* m3" "$TPWA_DATA/notify.log" && grep -q "Stroom: .* kWh" "$TPWA_DATA/notify.log" && ok "weekoverzicht met gas (m3) en stroom (kWh)" || no "weekoverzicht" "$(cat $TPWA_DATA/notify.log 2>&1)"
! grep -qi "rookmelder" "$TPWA_DATA/notify.log" && grep -q "CV-druk\|druk" "$TPWA_DATA/notify.log" && ok "NOTIFY_SMOKE=0: geen rookmeldingen, andere meldingen wel" || no "schakelaar" "$(cat $TPWA_DATA/notify.log)"
grep -q "ntfy-test1" "$W/pkgs.log" && ok "meldingen verstuurd naar het ingestelde adres" || no "ntfy verstuurd" "$(tail -3 $W/pkgs.log)"

echo; echo "$PASS geslaagd, $FAILN mislukt"; [ $FAILN -eq 0 ]
