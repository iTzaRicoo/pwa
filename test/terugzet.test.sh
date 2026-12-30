#!/bin/bash
# Test zelftest (public/selftest.sh) en terugzetten (rollback.sh, install.sh, cgi-bin/app) met alleen de
# BusyBox-applets van een echte Toon 2: installeren, bijwerken (vorige versie bewaard), met de hand terug en
# vooruit, en een kapotte update die de zelftest tegenhoudt en automatisch terugzet.
# Alles in een tijdelijke map (TPWA_*); raakt /etc/inittab en /mnt/data niet aan. Gebruik: bash test/terugzet.test.sh
set -u
cd "$(dirname "$0")/.."; ROOT=$PWD
W=$(mktemp -d /tmp/tpwa-terug.XXXX); PASS=0; FAILN=0
opruimen() { pkill -f "${W:?}" 2>/dev/null; for p in $(busybox ps | grep "[h]ttpd -p 8350" | awk '{print $1}'); do kill $p 2>/dev/null; done; sleep 0.3; rm -rf "${W:?}"; }; trap opruimen EXIT
ok() { PASS=$((PASS+1)); echo "  ✓  $1"; }
no() { FAILN=$((FAILN+1)); echo "  ✗  $1"; [ -n "${2:-}" ] && echo "       $2"; return 0; }
eq() { [ "$1" = "$2" ] && ok "$3" || no "$3" "kreeg: $1 | verwacht: $2"; }
NODE=$(command -v node)
mkdir -p "$W/bin" "$W/root/qmf/www" "$W/root/qmf/qml/apps" "$W/run" "$W/data"
for a in $(busybox --list); do grep -qxF "$a" test/toonroot/busybox-applets.txt && ln -s "$(command -v busybox)" "$W/bin/$a"; done
ln -sf "$(command -v busybox)" "$W/bin/busybox"; ln -sf "$(command -v curl)" "$W/bin/curl"
export PATH="$W/bin" TPWA_DATA="$W/data" TPWA_RUN="$W/run" TPWA_ROOT="$W/root" TPWA_INITTAB="$W/inittab" TPWA_NOWATCH=1
export TOON_URL=http://127.0.0.1:9 TOON_LOCAL=http://127.0.0.1:9 BXT_BIN=/bestaat/niet LOG=$W/climate.log PERS=$W/climate.pers SLEEP=30
echo "id:5:initdefault:" > "$W/inittab"
A=$W/data/app; C="http://127.0.0.1:8350/cgi-bin"
# release <versie>: kopie van public/ met dat versienummer (poort 8350 voor de test)
release() { rm -rf "$W/rel-$1"; cp -r public "$W/rel-$1"; echo "v$1" > "$W/rel-$1/version.txt"; sed -i "s/updPort:[0-9]*/updPort:8350/" "$W/rel-$1/config.js"; }
inst() { TPWA_REPO=x/x sh "$W/rel-$1/install.sh" "$W/rel-$1" > "$W/inst.out" 2>&1; }
ver() { cat "$1/version.txt" 2>/dev/null || echo geen; }
tok() { cat "$W/data/token"; }
J() { /usr/bin/env PATH=/usr/bin:/bin $NODE -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>{try{const j=JSON.parse(s);console.log(eval('j.'+process.argv[1]))}catch(e){console.log('ONGELDIG',e.message,s.slice(0,300))}})" "$1"; }
wacht() { for i in $(seq 1 ${2:-20}); do eval "$1" && return 0; sleep 1; done; return 1; }

echo "Installeren en bijwerken: vorige versie bewaren"
release 3.7.0; inst 3.7.0; R=$?
eq "$R $(ver $A) $(ver $W/data/app-vorige)" "0 v3.7.0 geen" "eerste installatie: geen vorige versie"
grep -q "zelftest na installatie: goed" "$W/run/toon-pwa-install.log" && ok "zelftest na installatie: goed (met de BusyBox-applets van de Toon)" || no "zelftest na installatie" "$(tail -n 25 $W/run/toon-pwa-install.log)"
release 3.7.1; inst 3.7.1
eq "$(ver $A) $(ver $W/data/app-vorige)" "v3.7.1 v3.7.0" "bijwerken: 3.7.0 bewaard als vorige versie"
inst 3.7.1; eq "$(ver $A) $(ver $W/data/app-vorige)" "v3.7.1 v3.7.0" "dezelfde versie opnieuw: de bewaarde oudere versie blijft"
[ ! -e "$A.old" ] && ok "geen app.old achtergebleven" || no "app.old"

echo "Zelftest"
O=$(curl -s "$C/app?op=selftest&tok=$(tok)")
eq "$(echo "$O" | J 'ok+" "+j.fouten+" "+j.items.filter(i=>i.niveau=="kritiek"&&i.ok).length')" "true 0 5" "op=selftest: geldige JSON, 0 fouten, de 5 kritieke controles goed"
echo "$O" | J 'items.map(i=>i.id).join(",")' | grep -q "syntaxis,programmas,functies,diensten" && ok "controleert bestanden, syntaxis, programma's, rekenfuncties en de app-diensten" || no "onderdelen" "$O"
eq "$(curl -s "$C/app?op=selftest_laatste&tok=$(tok)" | J 'fouten+" "+j.versie')" "0 v3.7.1" "op=selftest_laatste: bewaarde uitslag"
# meldingen op stderr (zoals 'Terminated' als de shell het afgebroken sleep meldt) zijn geen fout
printf '#!/bin/sh\necho Terminated >&2\nexec busybox sleep "$@"\n' > "$W/bin/sleep.t"; chmod +x "$W/bin/sleep.t"; mv "$W/bin/sleep" "$W/bin/sleep.org"; mv "$W/bin/sleep.t" "$W/bin/sleep"
sh "$A/selftest.sh" kritiek > "$W/st.out"; eq "$?" 0 "ruis op stderr (Terminated) geeft geen valse fout (en dus geen onnodig terugzetten)"
rm -f "$W/bin/sleep"; mv "$W/bin/sleep.org" "$W/bin/sleep"
echo "if then" >> "$A/cgi-hw.sh"; sh "$A/selftest.sh" kritiek > "$W/st.out"; R=$?
eq "$R" 2 "syntaxfout in een script: zelftest geeft fout (exit 2)"; grep -q "FOUT.*Syntaxfout in: cgi-hw.sh" "$W/st.out" && ok "en noemt het script" || no "melding syntaxis" "$(cat $W/st.out)"
cp "$W/rel-3.7.1/cgi-hw.sh" "$A/cgi-hw.sh"; mv "$A/klimaat-common.sh" "$W/kc"; sh "$A/selftest.sh" kritiek | grep -q "FOUT.*Ontbreekt: klimaat-common.sh" && ok "ontbrekend bestand gevonden" || no "ontbrekend bestand"
mv "$W/kc" "$A/klimaat-common.sh"; echo 0000 > "$A/tpwa.token"; sh "$A/selftest.sh" > "$W/st.out"; R=$?
eq "$R" 1 "token voor de app klopt niet: waarschuwing (exit 1), geen fout"; cp "$W/data/token" "$A/tpwa.token"
grep -q "zonder 'command'" "$W/st.out" || grep -q "BusyBox v" "$W/st.out" && ok "toont de BusyBox-versie" || no "busybox-info" "$(cat $W/st.out)"

echo "Met de hand terugzetten en weer vooruit"
eq "$(curl -s "$C/app?op=vorige&tok=$(tok)" | J 'nu+" "+j.vorige+" "+j.rollback')" "v3.7.1 v3.7.0 null" "op=vorige: huidige en bewaarde versie"
curl -s "$C/app?op=terugzetten&tok=$(tok)" | grep -q "Niet bevestigd" && ok "zonder bevestiging: geweigerd" || no "bevestiging"
sed -i "s/auto:false/auto:true/" "$A/config.js"
curl -s "$C/app?op=terugzetten&zeker=ja&tok=$(tok)" | grep -q '"naar":"v3.7.0"' && ok "op=terugzetten gestart" || no "terugzetten start"
wacht '[ "$(ver $A)" = v3.7.0 ] && grep -q "teruggezet: app v3.7.0" "$W/run/toon-pwa-install.log"' 25
eq "$(ver $A) $(ver $W/data/app-vorige)" "v3.7.0 v3.7.1" "teruggezet: 3.7.0 draait, 3.7.1 bewaard (vooruit kan)"
grep -q "auto:false" "$A/config.js" && grep -q "updPort:8350" "$A/config.js" && ok "instellingen meegenomen, automatisch bijwerken uit" || no "config" "$(cat $A/config.js)"
eq "$(cat $W/data/rollback.json | J 'van+" "+j.naar+" "+j.auto')" "v3.7.1 v3.7.0 false" "rollback.json: van, naar, met de hand"
wacht 'curl -s "$C/bxt?op=ping&tok=$(tok)" | grep -q pong' 10 && ok "app-diensten draaien weer" || no "diensten na terugzetten"
sh "$A/rollback.sh" > /dev/null 2>&1; eq "$(ver $A) $(ver $W/data/app-vorige)" "v3.7.1 v3.7.0" "rollback.sh nog eens: weer vooruit naar 3.7.1"
[ ! -e "$A.terug" ] && ok "geen tussenmap achtergebleven" || no "app.terug"

echo "Kapotte update: zelftest houdt hem tegen"
sed -i "s/auto:false/auto:true/" "$A/config.js"
release 3.7.2; printf 'if then\n' >> "$W/rel-3.7.2/cgi-slim.sh"; inst 3.7.2; R=$?
eq "$R $(ver $A)" "1 v3.7.1" "update naar 3.7.2 met syntaxfout: install.sh faalt en 3.7.1 staat terug"
[ ! -e "$W/data/app-vorige" ] && ok "de kapotte versie wordt niet als vorige versie aangeboden" || no "kapotte vorige" "$(ver $W/data/app-vorige)"
eq "$(cat $W/data/rollback.json | J 'van+" "+j.naar+" "+j.auto')" "v3.7.2 v3.7.1 true" "rollback.json: automatisch"
cat "$W/data/rollback.json" | J 'reden' | grep -q "Syntaxfout in: cgi-slim.sh" && ok "met de reden (welk script)" || no "reden" "$(cat $W/data/rollback.json)"
grep -q "auto:false" "$A/config.js" && ok "automatisch bijwerken uit (anders installeert hij 3.7.2 bij de volgende start opnieuw)" || no "auto uit"
wacht 'curl -s "$C/bxt?op=ping&tok=$(tok)" | grep -q pong' 10 && ok "app-diensten draaien weer na het automatisch terugzetten" || no "diensten na auto"
for p in $(busybox ps | grep "[h]ttpd -p 8350" | awk '{print $1}'); do kill $p; done; sleep 0.5
[ -f "$A/selftest.sh" ] || no "testopzet: selftest.sh hoort er hier te zijn"
sh "$A/selftest.sh" kritiek > "$W/st.out"; R=$?
[ $R = 2 ] && grep -q "FOUT.*poort 8350 geven geen antwoord" "$W/st.out" && ok "app-diensten gestopt: zelftest geeft fout, met de reden" || no "diensten gestopt" "rc=$R $(cat $W/st.out)"
release 3.7.3; rm "$W/rel-3.7.3/selftest.sh"; inst 3.7.3; R=$?
eq "$R $(ver $A)" "0 v3.7.3" "release zonder selftest.sh (oudere versie): installeert gewoon"
release 3.7.4; rm "$W/rel-3.7.4/klimaat-common.sh"; inst 3.7.4; eq "$(ver $A)" "v3.7.3" "release zonder klimaat-common.sh: zelftest faalt, terug naar 3.7.3"

echo "Verwijderen"
sh "$A/uninstall.sh" > /dev/null 2>&1
[ ! -e "$W/data/app" ] && [ ! -e "$W/data/app-vorige" ] && [ ! -e "$W/data/rollback.json" ] && ok "uninstall.sh haalt ook de bewaarde versie en de uitslagen weg" || no "uninstall" "$(ls $W/data)"

echo
echo "$PASS geslaagd, $FAILN mislukt"
[ $FAILN -eq 0 ]
