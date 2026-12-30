#!/bin/bash
# Test het ToonStore-pakket: bouwen, installeren zoals tsc dat doet (tarball van een tag), bijwerken, downgraden,
# verwijderen via de store en volledig verwijderen. Alles in een tijdelijke map. Gebruik: bash test/toonstore.test.sh
set -u
cd "$(dirname "$0")/.."; ROOT=$PWD; W=$(mktemp -d /tmp/tpwa-store.XXXX); PASS=0; FAILN=0
ok() { PASS=$((PASS+1)); echo "  ✓  $1"; }
no() { FAILN=$((FAILN+1)); echo "  ✗  $1"; [ -n "${2:-}" ] && echo "       $2"; return 0; }
opruimen() { pkill -f "${W:?}" 2>/dev/null; sleep 0.3; rm -rf "${W:?}"; }; trap opruimen EXIT
bash tools/build-toonstore.sh "$W/dist" > "$W/bouw.log" 2>&1 && ok "$(cat $W/bouw.log | cut -d: -f1)" || { no "bouwen" "$(cat $W/bouw.log)"; exit 1; }
P=$W/dist/toonopafstand; V=$(cat $P/version.txt)
mkdir -p "$W/bin"; for a in $(busybox --list); do ln -s "$(command -v busybox)" "$W/bin/$a"; done; ln -sf "$(command -v busybox)" "$W/bin/busybox"; ln -sf "$(command -v curl)" "$W/bin/curl"
TARP=$(command -v tar); NODE=$(command -v node); FULL=$PATH
export PATH="$W/bin" TPWA_DATA="$W/data" TPWA_RUN="$W/run" TPWA_ROOT="$W/root" TPWA_INITTAB="$W/inittab" TPWA_NOWATCH=1 SLEEP=2 TOON_URL=http://127.0.0.1:9 TPWA_GHAPI=http://127.0.0.1:9
Q=$W/root/qmf/qml/apps; mkdir -p "$Q" "$W/root/qmf/www" "$W/run"; echo "id:5:initdefault:" > "$W/inittab"
# zoals toonStoreInstall in het tsc-script: oude mappen weg, tarball uitpakken, map hernoemen, symlink
tsc_install() { rm -rf "${Q:?}"/toonopafstand*; mkdir -p "$W/t/ToonSoftwareCollective-toonopafstand-abc"; cp -r "$1/." "$W/t/ToonSoftwareCollective-toonopafstand-abc/"
  $TARP czf "$W/a.tgz" -C "$W/t" . ; rm -rf "${W:?}/t"; mkdir "$W/u"; tar xzf "$W/a.tgz" -C "$W/u"; mv "$W"/u/*toonopafstand* "$Q/toonopafstand-$2"; rm -rf "${W:?}/u"; ln -s "$Q/toonopafstand-$2" "$Q/toonopafstand"; }
start() { sh "$Q/toonopafstand/toonopafstand.sh" >/dev/null 2>&1; }
[ "$(ls "$P" | grep -c '\.qml$')" = 4 ] && grep -q "bron:'toonstore'" "$P/app/config.js" && ok "tegel op het hoofdniveau, app in app/, updates via de ToonStore" || no "inhoud"
sed -i "s/updPort:8099/updPort:8320/" "$P/app/config.js"
tsc_install "$P" $V; start
[ "$(cat $W/data/app/version.txt)" = "v$V" ] && [ "$(readlink $W/root/qmf/www/pwa)" = "$W/data/app" ] && ok "eerste installatie zonder internet: app staat in /mnt/data" || no "installatie" "$(tail -5 $W/run/toon-pwa-install.log)"
[ ! -d "$Q/toonopafstand/app" ] && [ -f "$Q/toonopafstand/ToonopafstandApp.qml" ] && [ "$(cat $Q/toonopafstand/version.txt)" = $V ] && ok "kopie op de systeemschijf opgeruimd, tegel en versie blijven" || no "opruimen" "$(ls $Q/toonopafstand)"
T=$(cat $W/data/token); curl -s "http://127.0.0.1:8320/cgi-bin/slim?op=regels&tok=$T" | grep -q '"ok":true' && ok "app-diensten draaien (ook cgi-bin/slim)" || no "diensten" "$(tail -3 $W/run/toon-pwa-server.log)"
grep -q "toonstore" "$W/run/toon-pwa-reinstall.log" || true; sh "$W/data/app/update.sh" check | grep -q "via de ToonStore" && ok "geen eigen updatecontrole bij GitHub" || no "update check"
echo 'NOTIFY_SMOKE=1' > "$W/data/notify.conf"; M1=$(cat $W/run/tpm.pid); start; [ "$(cat $W/run/tpm.pid)" = "$M1" ] && [ "$(ls -d $Q/toonopafstand* | wc -l)" = 2 ] && ok "scherm herstart: niets dubbel, bewaking blijft draaien" || no "herhaald"
# nieuwe versie
cp -r "$P" "$W/n"; echo 9.1.0 > "$W/n/version.txt"; echo v9.1.0 > "$W/n/app/version.txt"; tsc_install "$W/n" 9.1.0; start
[ "$(cat $W/data/app/version.txt)" = v9.1.0 ] && grep -q SMOKE "$W/data/notify.conf" && [ "$(cat $W/data/token)" = "$T" ] && ok "update via de ToonStore: nieuwe app, instellingen en token blijven" || no "update" "$(cat $W/data/app/version.txt)"
sleep 1; [ "$(cat $W/run/tpm.ver)" = v9.1.0 ] && ok "bewaking draait de nieuwe versie" || no "bewaking" "$(cat $W/run/tpm.ver)"
tsc_install "$P" $V; start; [ "$(cat $W/data/app/version.txt)" = v9.1.0 ] && ok "ouder pakket zet de app niet terug" || no "downgrade"
# onderbroken installatie: app/ blijft en wordt opnieuw geprobeerd
echo 9.2.0 > "$W/n/version.txt"; echo v9.2.0 > "$W/n/app/version.txt"; tsc_install "$W/n" 9.2.0; mv "$Q/toonopafstand/app/sw.js" "$W/sw"; start
[ "$(cat $W/data/app/version.txt)" = v9.1.0 ] && [ -d "$Q/toonopafstand/app" ] && mv "$W/sw" "$Q/toonopafstand/app/sw.js" && start; [ "$(cat $W/data/app/version.txt)" = v9.2.0 ] && ok "mislukte installatie laat de oude app staan en wordt later herhaald" || no "herhaling" "$(cat $W/data/app/version.txt)"
# verwijderen in de ToonStore
rm -rf "${Q:?}"/toonopafstand*; sh "$W/data/app/reinstall.sh"; [ ! -e "$Q/toonopafstand" ] && ok "in de ToonStore verwijderd: tegel komt niet vanzelf terug" || no "tegel terug"
# firmware-update met eigen GitHub-kanaal (geen toonstore-kenmerk): tegel wordt wel hersteld, nieuwere blijft
rm -f "$W/data/toonstore"; sh "$W/data/app/reinstall.sh"; [ "$(cat $Q/toonopafstand/version.txt)" = "$(cat public/toon-app/version.txt)" ] && ok "zonder ToonStore: tegel wordt hersteld" || no "tegel herstel"
echo 5.0.0 > "$Q/toonopafstand/version.txt"; sh "$W/data/app/reinstall.sh"; [ "$(cat $Q/toonopafstand/version.txt)" = 5.0.0 ] && ok "een nieuwere tegel wordt niet overschreven" || no "tegel overschreven"
# volledig verwijderen vanuit de app, met een stekker die een regel aan hield
PATH=$FULL $NODE test/fake/prijzen.js "$W" 8330 & FP=$!; sleep 1; echo 1 > "$W/sk1"; echo '127.0.0.1:8331,HWE-SKT,Boiler' > "$W/data/hw-devs.csv"; echo 'r1,1,zon,hw,127.0.0.1:8331,Boiler,500,5,100,5,15,0,2400' > "$W/data/slim.csv"; mkdir -p "$W/data/slim-aan"; date +%s > "$W/data/slim-aan/r1"
MP=$(cat $W/run/tpm.pid); C="http://127.0.0.1:8320/cgi-bin/app"
curl -s "$C?op=verwijder&tok=$T" | grep -q '"ok":false' && [ -d "$W/data/app" ] && ok "verwijderen vraagt een bevestiging" || no "bevestiging"
curl -s "$C?op=verwijder&zeker=ja&tok=$T" | grep -q '"ok":true'; for i in 1 2 3 4 5 6 7 8 9 10 11 12; do sleep 1; grep -q klaar "$W/run/toon-pwa-uninstall.log" 2>/dev/null && break; done
[ ! -e "$W/data/app" ] && [ ! -e "$W/root/qmf/www/pwa" ] && [ ! -e "$Q/toonopafstand" ] && ! grep -q '^tpwa:\|^tpts:' "$W/inittab" && grep -q '^id:5' "$W/inittab" && ok "app, webadres, tegel en opstartregels weg" || no "verwijderen" "$(ls $W/data $W/root/qmf/www $Q; cat $W/inittab; cat $W/run/toon-pwa-uninstall.log)"
{ [ ! -e /proc/$MP ] || grep -q "^State:.*Z" /proc/$MP/status; } && ! curl -s -m 2 "$C?op=apps" >/dev/null && ok "bewaking en app-diensten gestopt" || no "nog actief" "bewaking: $(tr "\000" " " < /proc/$MP/cmdline 2>/dev/null; grep State /proc/$MP/status 2>/dev/null) dienst: $(curl -s -m 2 "$C?op=apps" | cut -c1-80)"
[ "$(cat $W/sk1)" = 0 ] && ok "stekker die een regel aan hield staat uit" || no "stekker"; [ -f "$W/data/notify.conf" ] && ok "instellingen bewaard" || no "instellingen"
tsc_install "$P" $V; start; [ -f "$W/data/app/index.html" ] && sh "$W/data/app/uninstall.sh" alles && [ ! -e "$W/data" ] && ok "opnieuw installeren en daarna alles verwijderen" || no "alles" "$(ls $W/data 2>&1)"
kill $FP 2>/dev/null; echo; echo "$PASS geslaagd, $FAILN mislukt"; [ $FAILN -eq 0 ]
