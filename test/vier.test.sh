#!/bin/bash
# Test wat er in versie 4 bijkwam: wie is er thuis, vakantiewacht, kosten uitgelegd, ketelwacht, meldingen van de app zelf en rechten.
# Met alleen de BusyBox-applets van een echte Toon 2, een nep-Toon, en een klok die de test zelf zet (bestand 'nu').
# Nodig: TPWA_HULP = tpwa-hulp voor deze computer (tools/tpwa-hulp/maak.sh host). Gebruik: TPWA_HULP=... bash test/vier.test.sh
set -u; cd "$(dirname "$0")/.."; ROOT=$PWD; NODE="env TZ=Europe/Amsterdam $(command -v node)"; W=$(mktemp -d /tmp/tpwa-vier.XXXX); PASS=0; FAILN=0; P=8360; PIDS=""
trap 'for p in $PIDS; do kill $p 2>/dev/null; done; rm -rf "${W:?}"' EXIT
ok() { PASS=$((PASS+1)); echo "  ✓  $1"; }; no() { FAILN=$((FAILN+1)); echo "  ✗  $1"; [ -n "${2:-}" ] && echo "       $2"; return 0; }; eq() { [ "$1" = "$2" ] && ok "$3" || no "$3" "kreeg: $1 | verwacht: $2"; }
bevat() { case "$1" in *"$2"*) ok "$3" ;; *) no "$3" "kreeg: $1 | verwacht ergens: $2" ;; esac; }
mkdir -p "$W/bin" "$W/data/bin" "$W/run"; for a in $(busybox --list); do grep -qxF "$a" test/toonroot/busybox-applets.txt && ln -s "$(command -v busybox)" "$W/bin/$a"; done; ln -sf "$(command -v busybox)" "$W/bin/busybox"; ln -sf "$(command -v curl)" "$W/bin/curl"
# de klok: 'date' leest het bestand nu, behalve bij -d en -r
rm -f "$W/bin/date"; cat > "$W/bin/date" <<D
#!/bin/sh
case "\$1" in -d|-r) exec busybox date "\$@" ;; esac
exec busybox date -d "@\$(cat $W/nu)" "\$@"
D
chmod +x "$W/bin/date"; export TZ=CET-1CEST,M3.5.0,M10.5.0/3
[ -n "${TPWA_HULP:-}" ] || { echo "zet TPWA_HULP"; exit 2; }
printf '#!/bin/sh\ncase "$1" in wek|rond) echo "$@" >> %s/wek.log; exit 0 ;; esac\nexec %s "$@"\n' "$W" "$TPWA_HULP" > "$W/hulp"; chmod +x "$W/hulp"
export TPWA_HULP="$W/hulp" TPWA_DATA="$W/data" TPWA_RUN="$W/run" TOON_URL=http://127.0.0.1:$P TOON_LOCAL=http://127.0.0.1:$P TPWA_METEO=http://127.0.0.1:$P/meteo TPWA_ARP="$W/arp" TPWA_CLIMATE="$W/climate.log" TPWA_PUSHTEST=1 TPWA_NOWATCH=1 BXT_BIN=/bestaat/niet
TOK=0123456789abcdef0123456789abcdef; echo $TOK > "$W/data/token"; : > "$W/data/notify.log"; echo $$ > "$W/run/tpm.pid"      # de app start de bewaking zelf als die niet draait; hier niet
js() { $NODE -e "const fs=require('fs'),f='$W/toon.json';let S={};try{S=JSON.parse(fs.readFileSync(f))}catch{};$1;fs.writeFileSync(f,JSON.stringify(S))"; }
S() { $NODE -e "const S=JSON.parse(require('fs').readFileSync('$W/toon.json'));console.log($1)"; }
J() { $NODE -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>{try{const j=JSON.parse(s);console.log(eval('j.'+process.argv[1]))}catch(e){console.log('ONGELDIG',e.message,s.slice(0,300))}})" "$1"; }
klok() { busybox date -d "$1" +%s > "$W/nu"; }; later() { echo $(( $(cat "$W/nu") + $1 * 60 )) > "$W/nu"; }
# de bewaking zonder zijn eindeloze lus: dezelfde functies, door de test aangeroepen
sed '/^n=0; r=0$/,$d' public/toon-monitor.sh > "$W/mon.sh"; sed -i "s#^DIR=.*; DATA=#DIR=$ROOT/public; DATA=#; s#ln -sf \"\$LOG\" \"\$DIR/climate.log\"#true#" "$W/mon.sh"
M() { env PATH="$W/bin" LOG="$W/climate.log" PERS="$W/pers.log" PID="$W/run/test.pid" sh -c ". $W/mon.sh; trap - EXIT; rm -f \$PID; loadconf; $1" 2>&1; }
for n in gezin push thuis waak vakantie bxt app; do sed "s#__DIR__#$ROOT/public#" public/cgi-$n.sh > "$W/cgi-$n"; done; VAN=192.168.1.30; EX=""
CG() { n=$1; shift; env PATH="$W/bin" REMOTE_ADDR=$VAN $EX QUERY_STRING="$1&tok=$TOK" sh "$W/cgi-$n" | sed 1,4d; }
arp() { { echo "IP address       HW type     Flags       HW address            Mask     Device"; for x in "$@"; do echo "${x%=*}     0x1         0x2         ${x#*=}     *        wlan0"; done; echo "192.168.1.99     0x1         0x0         00:00:00:00:00:00     *        wlan0"; } > "$W/arp"; }
A=aa:bb:cc:00:00:01 B=aa:bb:cc:00:00:02; klok "2027-01-12 08:00:00"; js "S={currentTemp:2000,currentSetpoint:2000,programState:1,activeState:1}"; $NODE test/fake/toonvier.js "$W" $P & PIDS="$PIDS $!"; sleep 0.7; zet() { [ -f "$W/zet.log" ] && tr '\n' ';' < "$W/zet.log"; : > "$W/zet.log"; }

echo "Wie is er thuis"
arp 192.168.1.30=$A 192.168.1.31=$B
eq "$(CG thuis 'op=set&aan=1' | J ok)" false "aanzetten zonder telefoons kan niet"
eq "$(CG thuis 'op=erbij&naam=Ouder%2C%22' | J ok) $(VAN=192.168.1.31 CG thuis 'op=erbij&naam=Kind' | J ok) $(CG thuis 'op=erbij&naam=Weer' | J ok)" "true true false" "twee telefoons erbij, dezelfde niet nog eens"
bevat "$(VAN=127.0.0.1 CG thuis 'op=erbij&naam=x' | J error)" "via Tailscale" "buitenshuis toevoegen: duidelijke uitleg"
eq "$(CG thuis op=get | J 'personen.map(p=>p.naam+p.ik+p.thuis).join()')" "Oudertruetrue,Kindfalsetrue" "namen zonder komma's en aanhalingstekens, en wie ik ben" 
CG thuis 'op=set&aan=1&min=20&vv=0' >/dev/null; M thuis_tick; eq "$(zet)|$(cut -d'|' -f1,2 "$W/run/tpwa-thuis/status")" "|thuis|Ouder, Kind" "iedereen thuis: niets doen"
bevat "$(cat "$W/wek.log")" "wek 192.168.1.30 192.168.1.31" "de telefoons worden elke minuut gewekt"
arp 192.168.1.31=$B; later 30; M thuis_tick; eq "$(zet)" "" "één weg: de verwarming blijft"
arp; later 10; M thuis_tick; eq "$(zet)" "" "tien minuten stil: nog niet weg (een telefoon slaapt soms)"; later 11; M thuis_tick; eq "$(zet)" "stand 8 3;" "iedereen 20 minuten weg: verwarming op Weg"
bevat "$(tail -n 1 "$W/data/notify.log")" "Iedereen is weg" "met een melding"; later 1; M thuis_tick; eq "$(zet)" "" "en niet elke minuut opnieuw"
arp 192.168.1.77=$B; later 200; M thuis_tick; eq "$(zet)|$(S 'S.programState+" "+S.activeState')" "stand 1 1;|1 1" "iemand thuis, ook met een ander adres: programma loopt weer"; eq "$(grep Kind "$W/data/thuis.csv" | cut -d, -f4)" 192.168.1.77 "nieuw adres onthouden"
eq "$(cut -d, -f2,3 "$W/data/thuis.log")" "2,732" "thuiskomst onthouden: dinsdag 12:12"
arp; later 25; M thuis_tick >/dev/null; zet >/dev/null; js "S.programState=2;S.activeState=0;S.currentSetpoint=2100"; later 1; M thuis_tick; js "S.programState=1;S.activeState=1"; later 1; M thuis_tick; eq "$(zet)" "" "met de hand veranderd terwijl iedereen weg is: daar blijft hij af"
arp 192.168.1.30=$A; later 1; M thuis_tick; arp; for st in "0 1" "8 0" "4 4" "1 2" "1 3"; do set -- $st; js "S.programState=$1;S.activeState=$2"; later 25; M thuis_tick; done; eq "$(zet)" "" "programma uit, vastgehouden, vakantie, slapen of al op Weg: niets doen"
echo "1 2 3 4 5 6" > "$W/data/boost"; js "S.programState=1;S.activeState=1"; M thuis_tick; eq "$(zet)" "" "tijdens een Boost: niets doen"; rm "$W/data/boost"
js "S.weiger=1"; M thuis_tick; eq "$(cut -d'|' -f1 "$W/run/tpwa-thuis/status") $(ls "$W/data" | grep -c thuis.actief)" "fout 0" "de Toon weigert: dat staat er dan ook"; js "S.weiger=0"; M thuis_tick; eq "$(zet)" "stand 8 3;" "en de volgende minuut lukt het"
js "S.weiger=1"; arp 192.168.1.30=$A; M thuis_tick; eq "$(ls "$W/data" | grep -c thuis.actief)" 1 "thuiskomst terwijl de Toon weigert: niet vergeten"; js "S.weiger=0"; M thuis_tick; eq "$(zet)" "stand 1 1;" "en daarna alsnog terug"
arp; later 25; M thuis_tick; zet > /dev/null; eq "$(CG thuis 'op=set&aan=0' | J ok)|$(zet)" "true|stand 1 1;" "uitzetten: meteen weer het programma"; CG thuis 'op=set&aan=1' >/dev/null
echo "Snelkoppeling: ik ga weg, ik kom eraan"
K=$(grep Ouder "$W/data/thuis.csv" | cut -d, -f5); ST() { env PATH="$W/bin" QUERY_STRING="op=stand&k=$1&stand=$2" sh "$W/cgi-thuis" | sed 1,4d; }
arp 192.168.1.30=$A; M thuis_tick; zet >/dev/null; eq "$(ST $K weg | J tekst)" "Tot straks" "zonder token, met de eigen sleutel"; later 1; M thuis_tick; eq "$(zet)" "stand 8 3;" "meteen op Weg, ook al zit de telefoon nog op de wifi"
eq "$(ST $K onderweg | J ok)" true "ik kom eraan"; arp; later 1; M thuis_tick; eq "$(zet)" "stand 1 1;" "het programma loopt weer voordat je er bent"; bevat "$(tail -n 1 "$W/data/notify.log")" "komt eraan" "met de juiste tekst"
eq "$(ST 00000000000000000000 weg | J ok)$(ST 'x%22' weg | J ok)$(ST $K feest | J ok)$(env PATH="$W/bin" QUERY_STRING="op=set&k=$K&aan=0" sh "$W/cgi-thuis" | sed 1,4d | J ok)" falsefalsefalsefalse "verkeerde sleutel of iets anders ermee doen: geweigerd"
echo "Warm voor je gewone thuiskomst"
rm -rf "$W/run/tpwa-thuis"; for d in 05 12 19 26; do echo "$(busybox date -d "2027-01-$d 17:3${d%?}:00" +%s),2,$((1050 + ${d%?} * 5))"; done > "$W/data/thuis.log"; CG thuis 'op=set&aan=1&vv=1' >/dev/null; arp; klok "2027-02-02 12:00:00"; eq "$(M th_gewoon)" 1055 "gewone tijd op dinsdag: de middelste"
js "S={currentTemp:1700,currentSetpoint:2000,programState:1,activeState:1}"; M thuis_tick; later 30; M thuis_tick; eq "$(zet)" "stand 8 3;" "iedereen weg"; klok "2027-02-02 14:00:00"; M thuis_tick; eq "$(zet)" "" "drieënhalf uur van tevoren: nog niet"
klok "2027-02-02 14:40:00"; M thuis_tick; eq "$(zet)" "stand 1 1;" "drie graden te gaan, één graad per uur: drie uur eerder beginnen"; klok "2027-02-02 18:00:00"; M thuis_tick; eq "$(zet)" "" "een half uur later dan gewoon: nog even wachten"; klok "2027-02-02 18:40:00"; M thuis_tick; eq "$(zet)" "stand 8 3;" "een uur te laat en nog niemand: weer op Weg"; later 5; M thuis_tick; eq "$(zet)" "" "en vandaag niet nog eens"
printf '%s\n' "$(busybox date -d "2027-01-05 09:00" +%s),2,540" "$(busybox date -d "2027-01-12 17:00" +%s),2,1020" "$(busybox date -d "2027-01-19 23:00" +%s),2,1380" > "$W/data/thuis.log"; eq "$(M th_gewoon)" "" "geen duidelijke gewoonte: geen gok"
CG thuis 'op=set&aan=0' >/dev/null; rm -f "$W/data/thuis.actief"; zet >/dev/null

eq "$(env PATH="$W/bin" TZ= sh -c "unset TZ; date() { [ \"\$1\" = +%z ] && [ -z \"\$TZ\" ] && { echo +0000; return; }; command busybox date \"\$@\"; }; . public/cgi-common.sh; busybox date -d @1798758000 +%H:%M; busybox date -d @1814400000 +%H:%M" | tr '\n' ' ')" "00:00 $(TZ=CET-1CEST,M3.5.0,M10.5.0/3 busybox date -d @1814400000 +%H:%M) " "een Toon op Londense tijd krijgt de tijd van hier, ook in de zomer"

echo "Vakantie"
v() { $NODE -e "const t=s=>Math.floor(new Date(s)/1e3);console.log(JSON.stringify({entryId:'7',startTimeT:String(t('$1')),endTimeT:String(t('$2'))}))"; }
CG vakantie 'op=set&warm=1&wacht=1' >/dev/null; klok "2027-02-10 12:00:00"; js "S={currentTemp:1200,currentSetpoint:1200,programState:4,activeState:4,thuis:2000,vakantie:$(v 2027-02-08T10:00 2027-02-12T17:00)}"; M vak_tick; eq "$(zet)" "" "midden in de vakantie: niets aan de verwarming doen"
bevat "$(tail -n 1 "$W/data/notify.log")" "Alles goed thuis" "elke ochtend een kort bericht"; n=$(wc -l < "$W/data/notify.log"); later 60; M vak_tick; eq "$(wc -l < "$W/data/notify.log")" "$n" "één keer per dag"
js "const n=$(cat "$W/nu");S.meter={water_flow:[[n-900,2],[n-600,2],[n-300,3]]}"; M vak_tick; bevat "$(tail -n 1 "$W/data/notify.log")" "Er loopt water" "water terwijl je weg bent"; js "S.meter={};S.currentTemp=1000"; M vak_tick; bevat "$(tail -n 1 "$W/data/notify.log")" "koud in huis" "kouder dan ingesteld"
js "S.currentTemp=1200"; eq "$(CG vakantie op=get | J vooraf)" 510 "acht graden warmer kost hier acht uur, plus een halfuur speling"; klok "2027-02-12 08:20:00"; M vak_tick; eq "$(zet)" "" "tien minuten te vroeg: wachten"; klok "2027-02-12 08:35:00"; M vak_tick; eq "$(zet)" "vakantie weg;stand 8 1;" "op tijd beginnen met stoken"
M vak_tick; eq "$(zet)" "" "niet elke vijf minuten opnieuw"; klok "2027-02-12 17:01:00"; M vak_tick; eq "$(zet)$(ls "$W/data" | grep -c vakantie.terug)" "stand 1 1;0" "je bent terug: het programma neemt het over"
js "S.vakantie=$(v 2027-02-08T10:00 2027-02-14T17:00);S.programState=4;S.activeState=4;S.weiger=1"; klok "2027-02-14 09:00:00"; M vak_tick; js "S.weiger=0"; M vak_tick; eq "$(zet)" "vakantie weg;stand 8 1;" "de Toon weigerde eerst: vijf minuten later alsnog"; rm -f "$W/data/vakantie.terug"; CG vakantie 'op=set&warm=0&wacht=0' >/dev/null

echo "Kosten uitgelegd"
# dertig dagen: gas = 2 m3 + 0,5 m3 per graad onder de 18; 8 kWh per dag; gisteren tien graden kouder en 4 kWh meer
klok "2027-02-20 00:30:00"; printf 'LAT=52.30\nLON=6.75\n' > "$W/data/klimaat.conf"; echo "0.30,0.30,1.50,0.05,0.05,1" > "$W/data/tarief.csv"
js "const T=s=>Math.floor(new Date(s)/1e3),n=T('2027-02-20T00:00');S.meter={gas_quantity:[],elec_quantity_nt:[],elec_quantity_lt:[]};S.weer=[];let g=1e6,e=2e6;for(let t=n-32*86400;t<=n;t+=3600){S.meter.gas_quantity.push([t,Math.round(g)]);S.meter.elec_quantity_nt.push([t,Math.round(e)]);S.meter.elec_quantity_lt.push([t,500]);const d=Math.floor((n-t-1)/86400),w=d==0?-5:3+d%5;g+=(2000+500*(18-w))/24;e+=(d==0?12000:8000)/24}for(let d=32;d>=0;d--){const w=d==0?-5:3+(d)%5;S.weer.push([new Date((n-d*86400-43200)*1e3).toISOString().slice(0,10),w])}"
js "S.stil=1"; M dag_tick >/dev/null; eq "$([ -s "$W/data/dag.csv" ] && echo vol || echo leeg)" leeg "de Toon geeft nu geen standen: later opnieuw, niet leeg bewaren"; js "S.stil=0"; for i in $(seq 1 32); do M dag_tick >/dev/null; done; eq "$(ls "$W/run/tpwa-waak" | grep -c klaar)" 0 "het weer lukte nog niet: nog niet klaar"; later 31; M dag_tick; eq "$(wc -l < "$W/data/dag.csv" | tr -d ' ') $(ls "$W/run/tpwa-waak" | grep -c klaar)" "30 1" "een maand teruggehaald, één dag per minuut"
U=$(CG waak op=get); eq "$(echo "$U" | J uitleg.dag) $(echo "$U" | J uitleg.gas) $(echo "$U" | J uitleg.in)" "20270219 13500 12000" "gisteren: 13,5 m3 gas en 12 kWh"
eq "$(echo "$U" | J 'uitleg.helling')" 500 "geleerd uit eigen dagen: een graad kouder kost een halve kuub"; eq "$(echo "$U" | J 'uitleg.delen.weer.toFixed(1)') $(echo "$U" | J 'uitleg.delen.stroom.toFixed(2)') $(echo "$U" | J 'uitleg&&[j.uitleg.delen.gas,j.uitleg.delen.gasprijs,j.uitleg.delen.stroomprijs].map(x=>Math.abs(x)<0.15?0:x).join()')" "7.5 1.20 0,0,0" "duurder door het weer en door meer stroom, niet door de prijs"
eq "$(echo "$U" | J 'ok&&Math.abs(Object.values(j.uitleg.delen).reduce((a,x)=>a+(x||0),0)-(j.uitleg.kosten-j.uitleg.gewoon.kosten))<0.02' 2>/dev/null)" "$(echo true)" "de delen tellen op tot het verschil" 
eq "$(CG waak 'op=dag&d=20270101' | J uitleg.n) $(CG waak 'op=dag&d=x' | J ok)" "0 false" "dag zonder gegevens, en onzin"
echo "Ketelwacht"
bevat "$(CG waak op=get | J 'ketel.map(x=>x.id+x.staat).join()')" "aanleert,druknvt" "zonder metingen: geen oordeel"
mk() { $NODE -e "const o=[];for(let i=29;i>=0;i--){const d=new Date(Date.UTC(2027,1,19-i,12)).toISOString().slice(0,10).replace(/-/g,''),b=3+i%5;const r=($1)(i,b);o.push([d,2000,2000,b,r.g??(2000+500*(18-b)),8000,0,'','',r.b??300,r.s??15,20,r.d??1.6].join())}console.log(o.join('\n'))" > "$W/data/dag.csv"; }; KW() { M ketel_kijk | grep "^$1|" | cut -d'|' -f2; }
mk '(i,b)=>({})'; eq "$(KW aan)$(KW druk)$(KW gas)" okokok "alles gewoon: drie keer goed"; mk '(i,b)=>({s:i<3?45:15})'; eq "$(KW aan)" let "springt drie keer zo vaak aan"; mk '(i,b)=>({d:(1.8-(29-i)*0.02).toFixed(2)})'; bevat "$(M ketel_kijk)" "Over ongeveer 11 dagen" "druk zakt: wanneer bijvullen"
mk '(i,b)=>({d:[1.2,1.8,1.5,1.2,1.8,1.5][Math.floor((29-i)/5)]})'; bevat "$(M ketel_kijk)" "2 keer water bijgevuld" "te vaak bijgevuld"; mk '(i,b)=>({g:(2000+500*(18-b))*(i<5?1.4:1)})'; bevat "$(M ketel_kijk)" "40% meer gas" "vijf dagen meer gas dan het weer verklaart"; mk '(i,b)=>({b:0,s:0})'; eq "$(KW aan)" nvt "ketel aan een andere thermostaat: dat zegt hij eerlijk"
cl() { n=$(cat "$W/nu"); for i in $(seq 100 -1 1); do echo "$((n - i * 60)),$1,$2,$3,$4"; done > "$W/climate.log"; }; mk '(i,b)=>({})'; cl 1700 2000 0 0; bevat "$(M ketel_nu)" "slaat al drie kwartier niet aan" "te koud en geen vlam"; cl 1700 2000 1 60; bevat "$(M ketel_nu)" "wordt niet warmer" "wel vlam, niet warmer"; cl 1980 2000 0 0; eq "$(M ketel_nu)" "" "warm genoeg: niets aan de hand"; mk '(i,b)=>({b:0,s:0})'; cl 1700 2000 0 0; eq "$(M ketel_nu)" "" "ziet de Toon de ketel nooit branden: geen vals alarm"

echo "Meldingen van de app zelf"
tel() { $NODE -e "const c=require('crypto'),e=c.createECDH('prime256v1');e.generateKeys();const a=c.randomBytes(16).toString('base64url');const fs=require('fs'),f='$W/toon.json',S=JSON.parse(fs.readFileSync(f));(S.telefoon??={})['$1']={priv:e.getPrivateKey('base64url'),auth:a};fs.writeFileSync(f,JSON.stringify(S));console.log('ep='+encodeURIComponent('http://127.0.0.1:$P/push/$1')+'&p='+e.getPublicKey('base64url')+'&a='+a)"; }
eq "$(CG push op=get | J sleutel.length)" 87 "de Toon maakt zijn sleutel"; T1=$(tel een); I1=$(CG push "op=aan&$T1&naam=Telefoon%201" | J id); T2=$(tel twee); I2=$(CG push "op=aan&$T2&naam=Oma" | J id); eq "${#I1} $(CG push "op=aan&$T1&naam=Weer" | J id)" "32 $I1" "aanmelden, en opnieuw geeft dezelfde"
eq "$(CG push "op=test&id=$I1" | J ok)|$(cut -d'|' -f1,2,5 "$W/push.log")" "true|een|TEST|Je Toon" "proefmelding komt leesbaar aan"; : > "$W/push.log"
CG push "op=soort&id=$I2&uit=COLD,SMOKE" >/dev/null; M 'on COLD && send "Toon: koud" "Het is 7,5 graden \"brr\" \\ é" "" 3'; eq "$(cat "$W/push.log")" 'een|COLD|3|normal|Toon: koud|Het is 7,5 graden "brr" \ é' "alleen naar wie dit wil, met aanhalingstekens en accenten heel"
: > "$W/push.log"; M 'on SMOKE && send "ROOKMELDER: ALARM" "Zolder" "" 5'; eq "$(cut -d'|' -f1,4 "$W/push.log" | sort | tr '\n' ' ')" "een|high twee|high " "rookalarm gaat altijd naar iedereen, met voorrang"
js "delete S.telefoon.twee"; M 'on WATER && send a b "" 3'; eq "$(wc -l < "$W/data/push.csv" | tr -d ' ')" 1 "een telefoon die de app verwijderde wordt vergeten"; js "S.telefoon.een.stuk=1"; M 'on SMOKE && send a b "" 3'; eq "$?" 1 "niet bezorgd: dat weet de bewaking"; js "S.telefoon.een.stuk=0"
unset TPWA_PUSHTEST; for e in "https://evil.example/fcm.googleapis.com/abcdefgh" "http://192.168.1.1/xxxxxxxxxx" "https://fcm.googleapis.com.evil.nl/abcdefghij" "https://fcm.googleapis.com/a%22%0Aurl%3Dfile:///etc/passwd" "https://x@fcm.googleapis.com/abcdefghij"; do CG push "op=aan&ep=$e&p=$(echo "$T1" | sed 's/.*&p=\([^&]*\).*/\1/')&a=AAAAAAAAAAAAAAAAAAAAAA" | J ok; done | sort | uniq -c | tr -s ' ' > "$W/e"; eq "$(cat "$W/e")" " 5 false" "alleen echte bezorgdiensten"; export TPWA_PUSHTEST=1

echo "Rechten"
eq "$(CG gezin op=wie | J rol)" beheer "zonder instellingen is iedereen beheerder, zoals altijd"; eq "$(CG gezin 'op=set&aan=1&thuis=kijken' | J ok)$(CG gezin 'op=set&aan=1&thuis=kijken&code=12' | J ok)$(CG gezin 'op=set&aan=1&thuis=baas&code=1234' | J ok)$(CG gezin 'op=set&aan=1&thuis=kijken&code=1234&l1=a,b&r1=beheer' | J ok)" falsefalsefalsefalse "aanzetten zonder goede code, met onzin: geweigerd"
Z=$(CG gezin 'op=set&aan=1&thuis=kijken&alg=geen&code=4711&l1=kind%40voorbeeld.nl&r1=bedienen&n1=Kind&l2=ouder%40voorbeeld.nl&r2=beheer' | J sleutel); eq "${#Z} $(grep -c 4711 "$W/data/gezin.conf")" "32 0" "aan; de code zelf staat nergens"
eq "$(CG thuis op=get | J ok)$(CG bxt op=BoostStop | J ok)$(CG thuis 'op=set&aan=0' | J ok)$(CG app op=logs | J ok)$(CG gezin op=get | J ok)" truefalsefalsefalsefalse "thuis alleen kijken"; eq "$(CG app "op=tarief_set&n=1&sl=$Z" | J ok) $(CG gezin "op=get&sl=$Z" | J ok) $(CG gezin "op=get&sl=${Z%?}x" | J ok)" "true true false" "met de sleutel van de beheerder wel"
EX="TPWA_ROL=bedienen TPWA_WIE=kind@voorbeeld.nl"; eq "$(CG gezin op=wie | J 'rol+j.wie+j.via')" "bedienenkind@voorbeeld.nltailscale" "via Tailscale is bekend wie het is"; eq "$(CG bxt op=BoostStop | J ok)$(CG app 'op=verwijder&zeker=ja' | J ok)$(CG gezin 'op=set&aan=0' | J ok)" truefalsefalse "bedienen wel, instellen niet"; EX=""
eq "$(grep -cE "op=|[a-z_]+\)" public/cgi-common.sh >/dev/null; for c in 1111 2222 3333 4444 5555; do CG gezin "op=code&code=$c" | J ok; done | sort -u)$(CG gezin 'op=code&code=4711' | J error | cut -c1-7)" "falseTe vaak" "na vijf keer gokken ook de goede code even niet"; later 16; eq "$(CG gezin 'op=code&code=4711&naam=Tablet' | J sleutel.length)" 32 "een kwartier later wel"
EX="TPWA_ROL=bedienen TPWA_WIE=Kind@voorbeeld.nl"; CG gezin "op=code&code=4711&naam=Telefoon" >/dev/null; eq "$(head -n 1 "$W/data/gezin.csv") $(grep -ci kind@ "$W/data/gezin.csv")" "Kind@voorbeeld.nl,beheer,Telefoon 1" "code goed via Tailscale: ook de poortwachter weet het, zonder dubbele regel"; EX="TPWA_ROL=beheer TPWA_WIE=ouder@voorbeeld.nl"; bevat "$(CG gezin 'op=set&aan=1&thuis=kijken&l1=kind%40voorbeeld.nl&r1=beheer' | J error)" "jezelf buitensluiten" "jezelf buitensluiten kan niet"; CG gezin 'op=set&aan=0' >/dev/null; EX=""; eq "$(CG app op=logs | J ok)" true "weer uit: alles zoals het was"
grep -v '^#' public/cgi-common.sh | grep -qE "bxt:Set|app:notify|app:apply|app:verwijder|slim:regel_|hw:set" && no "instellen staat niet in de lijst van wat iedereen mag" || ok "instellen staat niet in de lijst van wat iedereen mag"
sleep 5; echo "Buitenshuis: met rechten loopt alles langs de poortwachter"   # de app legt de weg na het antwoord om; eerst dat laten aflopen
mkdir -p "$W/data/ts/bin" "$W/run/fakets" "$W/data/www8099/cgi-bin"; cp test/fake/tailscale "$W/data/ts/bin/tailscale"; cp test/fake/tailscaled "$W/data/ts/bin/tailscaled" 2>/dev/null; touch "$W/run/fakets/loggedin" "$W/run/fakets/httpsok"; python3 -c "import socket;s=socket.socket(socket.AF_UNIX);s.bind('$W/run/tailscaled.sock');s.listen(1)"
gcc -O1 -w -o "$W/httpd" tools/tpwa-httpd/tpwa-httpd.c; export TPWA_POORT="$W/httpd" TPWA_TOONPOORT=$P; TS() { env PATH="$W/bin" sh public/tailscale.sh serve >/dev/null 2>&1; grep -o "127.0.0.1:[0-9]*" "$W/run/fakets/serve" | tr '\n' ' '; }
eq "$(TS)" "127.0.0.1:80 127.0.0.1:8099 " "zonder rechten: rechtstreeks, zoals altijd"; printf 'AAN=1\nTHUIS=beheer\nCODE=a:b\n' > "$W/data/gezin.conf"; printf 'ouder@voorbeeld.nl,beheer,\nkind@voorbeeld.nl,bedienen,\n*,geen,\n' > "$W/data/gezin.csv"
eq "$(TS)" "127.0.0.1:8098 " "met rechten: alleen langs de poortwachter, ook /cgi-bin"; G() { curl -s -o /dev/null -w '%{http_code}' -H "Tailscale-User-Login: $1" "http://127.0.0.1:8098$2"; }; js "S={currentTemp:2000,currentSetpoint:2000,programState:1,activeState:1}"
eq "$(G kind@voorbeeld.nl '/happ_thermstat?action=changeSchemeState&state=8&temperatureState=3')$(G kind@voorbeeld.nl '/happ_thermstat?action=RemoveHoliday&entryId=1')$(G vreemd@x.nl '/happ_thermstat?action=getThermostatInfo')" 200403403 "en hij houdt zich eraan"
env PATH="$W/bin" sh public/poortwachter.sh ping; eq $? 0 "poortwachter leeft"; kill $(cat "$W/run/tpwa-poort.pid"); sleep 0.5; env PATH="$W/bin" sh public/poortwachter.sh ping; eq $? 1 "weg: dat merkt de bewaking"
sed -i s/AAN=1/AAN=0/ "$W/data/gezin.conf"; eq "$(TS)" "127.0.0.1:80 127.0.0.1:8099 " "rechten uit: weer rechtstreeks"; env PATH="$W/bin" sh public/poortwachter.sh start; eq "$(ls "$W/run" | grep -c tpwa-poort)" 0 "en geen poortwachter meer"
echo; echo "$PASS geslaagd, $FAILN mislukt"; [ $FAILN = 0 ]
