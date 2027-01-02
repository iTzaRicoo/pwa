#!/bin/bash
# Test stooklijn en slim voorverwarmen (public/klimaat-common.sh en cgi-klimaat.sh) met alleen de BusyBox-
# applets die ook op een echte Toon 2 staan (test/toonroot/busybox-applets.txt), een nep-bxt (ketel-
# instellingen en OpenTherm-gegevens) en een nep-Toon met nep-Open-Meteo. Gebruik: bash test/klimaat.test.sh
set -u
cd "$(dirname "$0")/.."; ROOT=$PWD; NODE=$(command -v node)
W=$(mktemp -d /tmp/tpwa-klimaat.XXXX); PASS=0; FAILN=0; PIDS=""
trap 'for p in $PIDS; do kill $p 2>/dev/null; done; rm -rf "${W:?}"' EXIT
ok() { PASS=$((PASS+1)); echo "  ✓  $1"; }
no() { FAILN=$((FAILN+1)); echo "  ✗  $1"; [ -n "${2:-}" ] && echo "       $2"; return 0; }
eq() { [ "$1" = "$2" ] && ok "$3" || no "$3" "kreeg: $1 | verwacht: $2"; }
# PATH: alleen applets die de Toon 2 ook heeft (zonder 'timeout', 'cksum', 'httpd', ...), plus curl
mkdir -p "$W/bin" "$W/data" "$W/run" "$W/k"
for a in $(busybox --list); do grep -qxF "$a" test/toonroot/busybox-applets.txt && ln -s "$(command -v busybox)" "$W/bin/$a"; done
ln -sf "$(command -v busybox)" "$W/bin/busybox"; ln -sf "$(command -v curl)" "$W/bin/curl"
for x in head od; do rm -f "$W/bin/$x"; printf '#!/bin/sh\nfor a in "$@"; do case "$a" in -c*|-N*) echo "%s: invalid option" >&2; exit 1;; esac; done\nexec busybox %s "$@"\n' $x $x > "$W/bin/$x"; chmod +x "$W/bin/$x"; done
[ -e "$W/bin/timeout" ] && no "testopzet: timeout hoort er niet te zijn" || ok "testomgeving zonder timeout en cksum, zoals de Toon 2"

# nep-bxt: GetDataSet (ketelmodule, OpenTherm-ketel), GetChSettings, SetChSettings; alles in $W/k
cat > "$W/k/bxt" <<'B'
#!/bin/sh
K=$(dirname "$0"); [ -f "$K/stil" ] && exit 1; N=""; SET=""; while [ $# -gt 0 ]; do case "$1" in -n) N=$2; shift ;; -a) A=$2 ;; -v) SET="$SET $A=$2"; shift ;; esac; shift; done
echo "hbxt_setActionName($N)"; echo "wait(-1)"
exec 3>&1 1>&2   # zoals de echte bxt op de Toon 2: het XML-antwoord gaat naar stderr
case "$N" in
  GetDataSet) echo "<u:GetDataSetResponse><thermostatInfo><boilerModuleConnected>$(cat $K/module)</boilerModuleConnected>"; echo "<haveOTBoiler>$(cat $K/otketel)</haveOTBoiler></thermostatInfo></u:GetDataSetResponse>" ;;
  GetChSettings) read ht mx rt < "$K/ch"; echo "<u:GetChSettingsResponse><maxHeaterTemp>$mx</maxHeaterTemp>"; echo "<maxHeatingRate>$rt</maxHeatingRate><heatingType>$ht</heatingType></u:GetChSettingsResponse>" ;;
  SetChSettings) echo "$SET" >> "$K/set.log"; [ -f "$K/weiger" ] && exit 0
    ht=$(echo "$SET" | sed -n 's/.*heatingType=\([0-9]*\).*/\1/p'); mx=$(echo "$SET" | sed -n 's/.*maxHeaterTemp=\([0-9]*\).*/\1/p'); rt=$(echo "$SET" | sed -n 's/.*maxHeatingRate=\([0-9.]*\).*/\1/p')
    echo "$ht $mx $rt" > "$K/ch" ;;
esac
B
chmod +x "$W/k/bxt"; echo 1 > "$W/k/module"; echo 1 > "$W/k/otketel"; echo "3 90 3.000000" > "$W/k/ch"
P=8340; $NODE test/fake/toonklimaat.js "$W" $P & PIDS="$PIDS $!"
export TPWA_DATA="$W/data" TPWA_RUN="$W/run" BXT_BIN="$W/k/bxt" TOON_URL=http://127.0.0.1:$P TPWA_METEO=http://127.0.0.1:$P/meteo TPWA_CLIMATE="$W/climate.log"
NU=$(date +%s)
ti() { printf '{"result":"ok","currentTemp":"%s","currentSetpoint":"%s","programState":"%s","activeState":"1","nextProgram":"1","nextState":"0","nextTime":"%s","nextSetpoint":"%s","otCommError":"%s","burnerInfo":"0"}' "$1" "$2" "$3" "$4" "$5" "${6:-0}" > "$W/ti.json"; }
otab() { # otab <aantal bijgewerkte regels> [buitentemp-hex]
  { printf "[{'dataId':'18', 'value0':'01', 'value1':'80', 'updated':'%s'}" "$([ "$1" -gt 0 ] && echo 5 || echo 0)"
    [ -n "${2:-}" ] && printf ",\n{'dataId':'27', 'value0':'%s', 'value1':'%s', 'updated':'4'}" "${2%??}" "${2#??}"
    printf "]\n"; } > "$W/ot.txt"; }
meteo() { sed "s/\"current\":{\"time\":[0-9]*,\"interval\":900,\"temperature_2m\":[-0-9.]*}/\"current\":{\"time\":$NU,\"interval\":900,\"temperature_2m\":$1}/" test/fake/open-meteo-voorbeeld.json > "$W/meteo.json"; }
ti 1900 1900 1 $((NU + 7200)) 2000; otab 6; meteo 6.8; sleep 0.6
cat > "$W/lib.sh" <<L
DIR="$ROOT/public"; DATA="$W/data"
. "\$DIR/cgi-common.sh"; . "\$DIR/klimaat-common.sh"
L
R() { env PATH="$W/bin" sh -c ". $W/lib.sh; $1"; }
TOK=0123456789abcdef0123456789abcdef; echo $TOK > "$W/data/token"
sed "s#__DIR__#$ROOT/public#" public/cgi-klimaat.sh > "$W/cgi-klimaat"
CG() { env PATH="$W/bin" QUERY_STRING="$1&tok=$TOK" sh "$W/cgi-klimaat" | sed 1,4d; }
J() { /usr/bin/env PATH=/usr/bin:/bin $NODE -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>{try{const j=JSON.parse(s);console.log(eval('j.'+process.argv[1]))}catch(e){console.log('ONGELDIG',e.message,s.slice(0,300))}})" "$1"; }
mx() { cut -d' ' -f2 "$W/k/ch"; }
sets() { [ -f "$W/k/set.log" ] && wc -l < "$W/k/set.log" | tr -d ' ' || echo 0; }

echo "Stooklijn: berekening (30° bij 20° buiten, 60° bij -10°, max 55°)"
printf 'STOOK_VOET=30\nSTOOK_KOUD=60\nSTOOK_MAX=55\n' > "$W/data/klimaat.conf"
eq "$(R 'for b in 25 20 5 0 -5 -10 -20 6.8; do printf "%s " $(stook_doel $b); done')" "30 30 45 50 55 55 55 43 " "lijn door beide punten, vlak daarbuiten, nooit boven het maximum"
printf 'STOOK_VOET=25\nSTOOK_KOUD=70\nSTOOK_MAX=90\n' > "$W/data/klimaat.conf"
eq "$(R 'for b in 20 -10 -15 2.5; do printf "%s " $(stook_doel $b); done')" "25 70 70 51 " "andere lijn: 25° en 70°, afronden op hele graden"
rm -f "$W/data/klimaat.conf"
eq "$(R 'echo $(kc STOOK_MAX 60) $(kc STOOK_AAN 0) $(kc LAT leeg)')" "60 0 leeg" "zonder instellingen: standaardwaarden"
printf 'STOOK_MAX=$(reboot)\nLAT=52.37;rm\n' > "$W/data/klimaat.conf"
eq "$(R 'echo $(kc STOOK_MAX 60) $(kc LAT leeg)')" "60 leeg" "klimaat.conf: alleen getallen worden gelezen, nooit iets uitgevoerd"
rm -f "$W/data/klimaat.conf"

echo "OpenTherm-controle: de stooklijn mag alleen met OpenTherm"
echo 0 > "$W/k/otketel"
R 'ot_check 0'; eq "$?" 1 "aan/uit-ketel (haveOTBoiler=0, zoals op de echte Toon van de test): geen OpenTherm"
R 'ot_check 0 >/dev/null; echo "$OT_WHY"' | grep -q "aan/uit" && ok "reden: aan/uit-aansluiting" || no "reden aan/uit" "$(R 'ot_check 0; echo $OT_WHY')"
O=$(CG "op=set&stook=1&max=60&voet=30&koud=60&vv=0&vvmax=120")
echo "$O" | grep -q "kan alleen aan als de Toon via OpenTherm" && ok "aanzetten geweigerd zonder OpenTherm, met de reden" || no "weigeren" "$O"
eq "$(R 'kc STOOK_AAN 0')$(sets)$(mx)" "0090" "niets opgeslagen en niets aan de ketel veranderd"
echo 1 > "$W/k/otketel"; echo 0 > "$W/k/module"
R 'ot_check 0 >/dev/null; echo "$OT_WHY"' | grep -q "niet verbonden" && ok "ketelmodule niet verbonden: nee" || no "module"
echo 1 > "$W/k/module"; ti 1900 1900 1 $((NU + 7200)) 2000 1
R 'ot_check 0 >/dev/null; echo "$OT_WHY"' | grep -q "Communicatiefout" && ok "communicatiefout (otCommError=1): nee" || no "otCommError"
ti 1900 1900 1 $((NU + 7200)) 2000 0; otab 0
R 'ot_check 0 >/dev/null; echo "$OT_WHY"' | grep -q "geen OpenTherm-gegevens" && ok "ketel vult de OpenTherm-tabel niet (updated=0): nee" || no "tabel"
otab 6; touch "$W/k/stil"
R 'ot_check 0 >/dev/null; echo "$OT_WHY"' | grep -q "niet te lezen" && ok "BoxTalk geeft geen antwoord: nee" || no "bxt stil"
rm -f "$W/k/stil"; env PATH="$W/bin" BXT_BIN=/bestaat/niet sh -c ". $W/lib.sh; ot_check 0" && no "zonder bxt" || ok "zonder bxt op de Toon: nee"
R 'ot_check 0'; eq "$?" 0 "alles in orde: ketelmodule, OpenTherm-ketel, geen fout, tabel gevuld"
eq "$(cat $W/run/tpwa-klimaat/ot.detail)" "1 1 0 1" "details voor de app (module, OT-ketel, fout, gevulde regels)"

echo "Instellingen via cgi-bin/klimaat (controle van de invoer)"
for q in "lat=91&lon=5" "lat=52.3%0Aevil&lon=5" "lat=52&lon=5;reboot" "max=95" "max=29" "voet=19" "koud=91" "voet=45&koud=40" "voet=45&max=40" "vvmax=10" "stook=2" "vv=ja"; do
  O=$(CG "op=set&$q"); echo "$O" | grep -q '"ok":false' || no "geweigerd: $q" "$O"; done
ok "ongeldige invoer geweigerd (12 gevallen, ook regeleinde en ; in de locatie)"
eq "$(cat "$W/data/klimaat.conf" 2>/dev/null)" "" "na geweigerde invoer niets opgeslagen"
O=$(CG "op=set&lat=52.3712&lon=4.8949&stook=0&max=60&voet=30&koud=60&vv=0&vvmax=120")
eq "$(echo "$O" | J 'lat+" "+j.lon')" "52.37 4.89" "locatie op twee decimalen bewaard"
grep -qvE '^[A-Z_]+=-?[0-9][0-9.]*$' "$W/data/klimaat.conf" && no "conf" "$(cat $W/data/klimaat.conf)" || ok "klimaat.conf bevat alleen SLEUTEL=getal"
grep -q "latitude=52.37&longitude=4.89&current=temperature_2m&hourly=temperature_2m" "$W/meteo.log" && ok "weer opgehaald bij Open-Meteo voor de locatie" || no "meteo-aanroep" "$(cat $W/meteo.log)"
eq "$(echo "$O" | J 'buiten+" "+j.bron+" "+j.verwachting.length')" "6.8 weer 6" "buitentemperatuur en verwachting (6 uur) in de app"

echo "Stooklijn aan"
O=$(CG "op=set&stook=1&max=60&voet=30&koud=60")
eq "$(echo "$O" | J 'stook+" "+j.stookstatus.staat+" "+j.orig+" "+j.stookstatus.doel')" "1 actief 90 43" "aan: oorspronkelijke 90° bewaard, doel 43° bij 6,8° buiten"
eq "$(mx)" 43 "ketel: maximale aanvoer nu 43°"
eq "$(tail -n 1 $W/k/set.log)" " heatingType=3 maxHeaterTemp=43 maxHeatingRate=3" "soort verwarming en opwarmsnelheid blijven gelijk (3.000000 -> 3)"
grep -q "90 -> 43 graden (buiten 6.8 graden (Open-Meteo))" "$W/data/klimaat.log" && ok "logboek: wat er veranderde en waarom" || no "log" "$(cat $W/data/klimaat.log)"
N=$(sets); meteo 6.0; R 'weer_haal nu; stook_tick nu'
eq "$(sets) $(mx)" "$N 43" "1 graad verschil (doel 44°): niet schrijven"
meteo 1.0; R 'weer_haal nu; stook_tick nu'; eq "$(mx)" 49 "kouder (1°): 49°"
N=$(sets); R 'stook_tick'; eq "$(sets)" "$N" "binnen 15 minuten: de bewaking doet niets"
CG "op=set&max=45" >/dev/null; eq "$(mx)" 45 "maximale aanvoer 45° ingesteld: nooit hoger"
otab 6 FD80; CG "op=set&max=90" >/dev/null
eq "$(mx)" 53 "buitenvoeler van de ketel (-2,5°) gaat voor het weer: 53°"
grep -q "buitenvoeler van de ketel" "$W/run/tpwa-klimaat/stook.status" && ok "bron in de toestand: buitenvoeler" || no "bron" "$(cat $W/run/tpwa-klimaat/stook.status)"
otab 6; rm -f "$W/meteo.json" "$W/run/tpwa-klimaat/weer"; R 'weer_haal nu; stook_tick nu'
eq "$(mx)" 90 "geen buitentemperatuur: de ingestelde maximale aanvoer (90°)"
grep -q "weer niet te halen" "$W/run/tpwa-klimaat/stook.status" && ok "reden: weer niet te halen" || no "reden weer"
M1=$(wc -l < $W/meteo.log); R 'weer_haal'; R 'weer_haal'; eq "$(wc -l < $W/meteo.log)" "$M1" "na een fout pas na 10 minuten opnieuw naar Open-Meteo"
meteo 6.8; R 'weer_haal nu; stook_tick nu'; eq "$(mx)" 43 "weer terug: 43°"
touch "$W/k/weiger"; meteo 1.0; R 'weer_haal nu; stook_tick nu'
grep -q "^fout|" "$W/run/tpwa-klimaat/stook.status" && grep -q "mislukt (Toon geeft 43)" "$W/data/klimaat.log" && ok "Toon neemt de waarde niet aan: fout gemeld, teruggelezen waarde in het log" || no "weigeren" "$(cat $W/run/tpwa-klimaat/stook.status)"
rm -f "$W/k/weiger"

echo "Stooklijn: OpenTherm weg, uitzetten, terugzetten van een versie"
echo 0 > "$W/k/otketel"; R 'stook_tick nu'
eq "$(mx) $([ -f $W/data/stook.orig ] && echo bewaard || echo weg)" "90 weg" "OpenTherm weg: oorspronkelijke 90° terug"
grep -q "^gepauzeerd|De Toon ziet geen OpenTherm-ketel" "$W/run/tpwa-klimaat/stook.status" && ok "toestand: gepauzeerd, met de reden" || no "pauze" "$(cat $W/run/tpwa-klimaat/stook.status)"
N=$(sets); R 'stook_tick nu'; eq "$(sets)" "$N" "gepauzeerd: niets meer naar de ketel"
echo 1 > "$W/k/otketel"; R 'stook_tick nu'; eq "$(mx) $(cat $W/data/stook.orig)" "49 90" "OpenTherm terug: stooklijn weer actief, 90° opnieuw bewaard"
CG "op=set&stook=0" >/dev/null
eq "$(mx) $([ -f $W/data/stook.orig ] && echo bewaard || echo weg)" "90 weg" "uitgezet in de app: 90° terug"
grep -q "teruggezet op 90 graden (stooklijn uitgezet)" "$W/data/klimaat.log" && ok "logboek: teruggezet" || no "log terug"
CG "op=set&stook=1" >/dev/null; R 'klimaat_uit "app verwijderd"'
eq "$(mx) $(R 'kc STOOK_AAN 9')$(R 'kc VV_AAN 9')" "90 00" "klimaat_uit (verwijderen of terugzetten): alles uit, 90° terug"
echo "3 70 3.000000" > "$W/k/ch"; CG "op=set&stook=1" >/dev/null; echo 0 > "$W/k/otketel"; rm -f "$W/run/tpwa-klimaat/ot"
touch "$W/k/stil"; R 'stook_tick nu'
eq "$(cat $W/data/stook.orig 2>/dev/null)" 70 "ketel tijdelijk niet te lezen: oorspronkelijke waarde blijft bewaard (later opnieuw)"
rm -f "$W/k/stil"; R 'stook_tick nu'; eq "$(mx) $([ -f $W/data/stook.orig ] && echo bewaard || echo weg)" "70 weg" "daarna alsnog teruggezet"
CG "op=set&stook=0" >/dev/null; echo 1 > "$W/k/otketel"

echo "Slim voorverwarmen: opwarmsnelheid leren"
: > "$W/climate.log"; R 'rm -f $KR/vv.rate; vv_rate' | grep -q "^100 standaard" && ok "zonder metingen: 1 graad per uur (standaard)" || no "standaard" "$(R 'rm -f $KR/vv.rate; vv_rate')"
# drie ochtenden: om 06:30 van 15 naar 20 graden, 1,5 graad per uur
for d in 3 2 1; do b=$(( NU - d * 86400 )); awk -v b=$b 'BEGIN{T=1500; for(m=0;m<240;m++){t=b+m*60; S=(m<30?1500:2000); if(m>=30&&T<2000)T=1500+int((m-30)*150/60); if(T>2000)T=2000; printf "%d,%d,%d,0,0\n", t, T, S}}' >> "$W/climate.log"; done
eq "$(R 'rm -f $KR/vv.rate; vv_rate')" "150 geleerd 18" "geleerd uit het klimaatlog: 1,5 graad per uur (18 vensters van 30 minuten)"
# zoals op een Toon die zelf voorverwarmt: setpoint springt pas als het al warm is; de brander (3) stookt
# eerder: 2 ochtenden 50 minuten met 1,2 graad per uur, en 1 te korte periode (15 min) die niet telt
: > "$W/climate.log"; for d in 2 1; do b=$(( NU - d * 86400 )); awk -v b=$b 'BEGIN{for(m=0;m<90;m++){t=b+m*60; br=(m>=10&&m<60)?3:0; T=1880+(m>=10?int(((m<60?m:60)-10)*120/60):0); printf "%d,%d,%d,%d,0\n", t, T, T, br}}' >> "$W/climate.log"; done
awk -v b=$((NU - 3600)) 'BEGIN{for(m=0;m<15;m++)printf "%d,%d,%d,3,0\n", b+m*60, 1900+m*5, 1900}' >> "$W/climate.log"
eq "$(R 'rm -f $KR/vv.rate; vv_rate')" "120 geleerd 2" "ook geleerd uit stookperiodes (brander 3, voorverwarmen van de Toon): 1,2 graad per uur"
: > "$W/climate.log"; for d in 3 2 1; do b=$(( NU - d * 86400 )); awk -v b=$b 'BEGIN{T=1500; for(m=0;m<240;m++){t=b+m*60; S=(m<30?1500:2000); if(m>=30&&T<2000)T=1500+int((m-30)*150/60); if(T>2000)T=2000; printf "%d,%d,%d,0,0\n", t, T, S}}' >> "$W/climate.log"; done
R 'rm -f $KR/vv.rate'

echo "Slim voorverwarmen: wanneer beginnen"
CG "op=set&vv=1&vvmax=120" >/dev/null; rm -f "$W/setpoint.log" "$W/run/tpwa-klimaat/buiten.log"
ti 1700 1500 1 $((NU + 3 * 3600)) 2000; R 'vv_tick'
grep -q "^gepland|Begint om" "$W/run/tpwa-klimaat/vv.status" && [ ! -f "$W/setpoint.log" ] && ok "3 uur van tevoren: gepland (3 graden bij 1,5/uur = 120 min), nog niets gedaan" || no "gepland" "$(cat $W/run/tpwa-klimaat/vv.status)"
eq "$(cut -d'|' -f6 $W/run/tpwa-klimaat/vv.status)" 120 "120 minuten eerder beginnen"
ti 1700 1500 1 $((NU + 110 * 60)) 2000; R 'vv_tick'
eq "$(cat $W/setpoint.log 2>/dev/null)" 2000 "binnen die 120 minuten: de Toon gaat nu al naar 20 graden"
grep -q "^bezig|" "$W/run/tpwa-klimaat/vv.status" && ok "toestand: bezig" || no "bezig"
R 'vv_tick'; R 'vv_tick'; eq "$(wc -l < $W/setpoint.log)" 1 "daarna (Toon staat tijdelijk op 20 graden): niet opnieuw"
grep -q "^bezig|" "$W/run/tpwa-klimaat/vv.status" && ok "toestand blijft: bezig" || no "status overschreven" "$(cat $W/run/tpwa-klimaat/vv.status)"
grep -q "voorverwarmen: 20,0 graden om" "$W/data/klimaat.log" && ok "logboek: voorverwarmen met de reden" || no "log vv"
rm -f "$W/setpoint.log" "$W/run/tpwa-klimaat/vv.gedaan"
ti 1700 1500 2 $((NU + 60 * 60)) 2000; R 'vv_tick'; [ ! -f "$W/setpoint.log" ] && grep -q "programma staat niet aan" "$W/run/tpwa-klimaat/vv.status" && ok "handmatig/tijdelijk: niets doen" || no "handmatig"
ti 1700 1500 1 $((NU + 60 * 60)) 2000; echo x > "$W/data/boost"; R 'vv_tick'; [ ! -f "$W/setpoint.log" ] && ok "tijdens een Boost: niets doen" || no "boost"; rm -f "$W/data/boost"
ti 1700 2000 1 $((NU + 60 * 60)) 1800; R 'vv_tick'; [ ! -f "$W/setpoint.log" ] && grep -q "niet warmer" "$W/run/tpwa-klimaat/vv.status" && ok "volgende stand niet warmer: niets doen" || no "niet warmer"
ti 1990 1500 1 $((NU + 10 * 60)) 2000; R 'vv_tick'; [ ! -f "$W/setpoint.log" ] && ok "al bijna warm genoeg (19,9 graden voor 20): niets doen" || no "bijna warm"
CG "op=set&vv=0" >/dev/null; ti 1700 1500 1 $((NU + 30 * 60)) 2000; R 'vv_tick'; [ ! -f "$W/setpoint.log" ] && ok "uitgezet: niets doen" || no "vv uit"

echo "Slim voorverwarmen: weersverwachting"
CG "op=set&vv=1&vvmax=240" >/dev/null; rm -f "$W/setpoint.log"
for i in 1 2 3 4 5 6 7 8; do echo "$((NU - i * 3600)) 8.0"; done > "$W/run/tpwa-klimaat/buiten.log"
printf '%s 2.0\n' $((NU + 3600)) > "$W/run/tpwa-klimaat/verwachting"
eq "$(R 'vv_factor 2.0') $(R 'vv_factor 8.0') $(R 'vv_factor 30') $(R 'vv_factor -30')" "118 100 70 160" "factor: 6 graden kouder = 18% langer; begrensd tussen 0,7 en 1,6"
# 2 graden bij 1,5/uur = 80 min; met verwachting 2 graden (gemiddeld 8): 94 min
ti 1800 1500 1 $((NU + 88 * 60)) 2000; R 'vv_tick'
eq "$(cat $W/setpoint.log 2>/dev/null)" 2000 "88 min van tevoren: zonder weer te vroeg (80 min), met de kou van straks nu beginnen (94 min)"
rm -f "$W/setpoint.log" "$W/run/tpwa-klimaat/vv.gedaan"; printf '%s 8.0\n' $((NU + 3600)) > "$W/run/tpwa-klimaat/verwachting"
ti 1800 1500 1 $((NU + 88 * 60)) 2000; R 'vv_tick'
[ ! -f "$W/setpoint.log" ] && eq "$(cut -d'|' -f6 $W/run/tpwa-klimaat/vv.status)" 80 "zelfde moment, normaal weer: 80 min, dus nog wachten" || no "normaal weer" "$(cat $W/setpoint.log)"
CG "op=set&vv=0" >/dev/null

echo "Bewaking: één ronde met stooklijn en voorverwarmen"
cp -r public "$W/app"   # de bewaking legt een climate.log-koppeling in zijn eigen map
CG "op=set&stook=1&vv=1" >/dev/null; rm -f "$W/run/tpwa-klimaat/stook.t"; meteo 6.8; rm -f "$W/run/tpwa-klimaat/weer"
env PATH="$W/bin" TPWA_NOWATCH=1 MAXLOOPS=1 SLEEP=0 LOG=$W/climate.log PERS=$W/climate.pers ST=$W/tpm PID=$W/tpm.pid BOILERVALUES=$W/geen sh "$W/app/toon-monitor.sh" >/dev/null 2>&1
grep -q "^actief|" "$W/run/tpwa-klimaat/stook.status" && [ -s "$W/run/tpwa-klimaat/vv.status" ] && ok "toon-monitor.sh voert stooklijn en voorverwarmen uit" || no "monitor" "$(cat $W/run/tpwa-klimaat/stook.status 2>&1)"
O=$(CG "op=get"); eq "$(echo "$O" | J 'ot.ok+" "+j.stookstatus.staat+" "+j.snelheid+" "+(j.log.length>0)')" "true actief 150 true" "op=get: geldige JSON met alles voor de app"
for OTB in $(find "$W" /tmp/tpwa-klimaat* -name ot -type f 2>/dev/null); do touch -d "20 minutes ago" "$OTB"; done; O=$(CG "op=get&snel=1"); eq "$(echo "$O" | J 'ot.vers+" "+j.ot.ok')" "false true" "snel=1: meteen de vorige uitslag, en erbij dat hij oud is"; O=$(CG "op=get"); eq "$(echo "$O" | J 'ot.vers+" "+j.ot.ok')" "true true" "daarna de verse"
CG "op=set&stook=0&vv=0" >/dev/null

echo
echo "$PASS geslaagd, $FAILN mislukt"
[ $FAILN -eq 0 ]
