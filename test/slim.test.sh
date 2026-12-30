#!/bin/bash
# Test uurprijzen en slim schakelen (public/slim-common.sh en cgi-slim.sh) met BusyBox, een instelbare klok,
# nep-prijsbronnen en nep-sockets. Gebruik: bash test/slim.test.sh
set -u
cd "$(dirname "$0")/.."; ROOT=$PWD; NODE=$(command -v node)
W=$(mktemp -d /tmp/tpwa-slim.XXXX); PASS=0; FAILN=0; PIDS=""
trap 'for p in $PIDS; do kill $p 2>/dev/null; done; rm -rf "${W:?}"' EXIT
ok() { PASS=$((PASS+1)); echo "  ✓  $1"; }
no() { FAILN=$((FAILN+1)); echo "  ✗  $1"; [ -n "${2:-}" ] && echo "       $2"; return 0; }
eq() { [ "$1" = "$2" ] && ok "$3" || no "$3" "kreeg: $1 | verwacht: $2"; }
mkdir -p "$W/bin" "$W/data" "$W/run"; for a in $(busybox --list); do ln -s "$(command -v busybox)" "$W/bin/$a"; done
ln -sf "$(command -v curl)" "$W/bin/curl"
# instelbare klok: 'date' leest $W/now
rm -f "$W/bin/date"; cat > "$W/bin/date" <<'D'
#!/bin/sh
for a in "$@"; do case "$a" in -d|-r|-d*) exec busybox date "$@" ;; esac; done
exec busybox date -d "@$(cat "$KLOK")" "$@"
D
ln -sf "$(command -v busybox)" "$W/bin/busybox"; chmod +x "$W/bin/date"
export KLOK="$W/now" TZ=Europe/Amsterdam TPWA_DATA="$W/data" TPWA_RUN="$W/run" TPWA_EZ=http://127.0.0.1:8310/ez TPWA_EE=http://127.0.0.1:8310/ee TOON_URL=http://127.0.0.1:8315/api
$NODE test/fake/prijzen.js "$W" 8310 & PIDS="$PIDS $!"
MOCK=1 PORT=8315 $NODE server.js >/dev/null & PIDS="$PIDS $!"; sleep 1.2
at() { /usr/bin/date -d "TZ=\"Europe/Amsterdam\" $1" +%s > "$KLOK"; }
plus() { echo $(( $(cat "$KLOK") + $1 )) > "$KLOK"; }
cat > "$W/lib.sh" <<L
DIR="$ROOT/public"; DATA="$W/data"; ST="$W/run/tpm"; mkdir -p "\$ST"
on() { [ ! -f "$W/stil" ]; }; cool() { return 0; }; send() { echo "\$1|\$2" >> "$W/send.log"; }
. "\$DIR/hw-common.sh"; . "\$DIR/slim-common.sh"; mkdir -p "\$SR" "\$SA" "\$PD"; p_conf; hw_conf
L
R() { env PATH="$W/bin" sh -c ". $W/lib.sh; $1"; }
# net WATT: stand van de P1-meter nu;  loop MINUTEN: laat de bewaking zo veel minuten draaien
net() { echo "$1" > "$W/watt"; }
loop() { for i in $(seq 1 $1); do plus 60; mkdir -p "$W/run/tpwa-hw"; [ -s "$W/watt" ] && echo "$(cat "$KLOK"),1,1,1,1,1,$(cat "$W/watt")" > "$W/run/tpwa-hw/now"; R slim_tick; done; }
sk() { echo "$(cat $W/sk1)$(cat $W/sk2)$(cat $W/sk3)"; }

echo "Tijd en zomertijd (awk zonder mktime)"
for t in "2026-03-29 01:59:59" "2026-03-29 03:00:00" "2026-07-01 12:00" "2026-10-25 01:30" "2026-10-25 05:00" "2026-12-31 23:30" "2027-01-01 00:30" "2028-02-29 13:00" "2031-03-30 04:00"; do
  e=$(/usr/bin/date -d "TZ=\"Europe/Amsterdam\" $t" +%s); g=$(R "awk -v t=$e \"\$AWKL\"'BEGIN{print lh(t), ly(t)}'"); w="$(/usr/bin/date -d @$e +%-H) $(/usr/bin/date -d @$e +%Y)"; [ "$g" = "$w" ] || no "uur/jaar voor $t" "$g / $w"; done; ok "plaatselijk uur en jaar kloppen (ook rond zomertijd en jaarwisseling)"

echo "Prijzen ophalen"
at "2026-12-22 09:10"; echo 2026-12-22 > "$W/MORGEN"; echo '1,0.02,,0.01,0,0.20,0,0.06,,1' > "$W/data/prijs.csv"
eq "$(R p_need)" vandaag "zonder prijzen: vandaag ophalen"
R p_fetch && eq "$(wc -l < $W/data/prijs/uur.csv)" 24 "EnergyZero: 24 uren van vandaag" || no "p_fetch"
eq "$(head -1 $W/data/prijs/uur.csv)" "$(/usr/bin/date -d 'TZ="Europe/Amsterdam" 2026-12-22' +%s),0.10000" "marktprijs zonder btw, epoch van middernacht"
grep -q ",-0.02000$" "$W/data/prijs/uur.csv" && ok "negatieve prijs blijft negatief" || no "negatief"
eq "$(cut -d, -f2 $W/data/prijs/gas.csv)" 0.66000 "gasprijs van vandaag"
R p_need >/dev/null && no "p_need 's ochtends" || ok "'s ochtends niets meer te halen"
at "2026-12-22 14:30"; eq "$(R p_need)" morgen "'s middags: prijzen van morgen ophalen"
echo 2026-12-23 > "$W/MORGEN"; R p_fetch; eq "$(wc -l < $W/data/prijs/uur.csv)" 48 "vandaag en morgen, zonder dubbele uren"
eq "$(R 'awk -F, -v OPS=$P_OPS -v EBV= -v EBE="$EBE" "$AWKL"'"'"'NR==1{printf "%.5f",allin($1,$2)}'"'"' $PD/uur.csv')" 0.25185 "alles erbij: markt x 1,21 + opslag + energiebelasting 2026"
eq "$(R 'echo "1798800000,0.1" | awk -F, -v OPS=0.02 -v EBV= -v EBE="$EBE" "$AWKL"'"'"'{printf "%.5f",allin($1,$2)}'"'"'')" 0.24750 "vanaf 1 januari 2027 de energiebelasting van 2027"
cp "$W/data/prijs/uur.csv" "$W/ez.csv"; rm -f "$W/data/prijs/uur.csv"; touch "$W/EZ_UIT"; R p_fetch; cmp -s "$W/ez.csv" "$W/data/prijs/uur.csv" && ok "tweede bron (easyEnergy) geeft precies dezelfde uren" || no "easyEnergy" "$(diff $W/ez.csv $W/data/prijs/uur.csv | head -4)"
rm -f "$W/data/prijs/uur.csv"; touch "$W/EE_UIT"; R p_fetch && no "beide bronnen stuk" || { [ -s "$W/data/prijs/fout" ] && ok "beide bronnen stuk: fout vastgelegd" || no "fout"; }
rm -f "$W/EZ_UIT" "$W/EE_UIT"
for d in "2026-10-25 25" "2027-03-28 23"; do set -- $d; at "$1 09:00"; echo $1 > "$W/MORGEN"; rm -f "$W/data/prijs/uur.csv"; R p_fetch; cp "$W/data/prijs/uur.csv" "$W/ez.csv"; n=$(wc -l < "$W/ez.csv"); touch "$W/EZ_UIT"; rm -f "$W/data/prijs/uur.csv"; R p_fetch; rm -f "$W/EZ_UIT"
  [ $n = $2 ] && cmp -s "$W/ez.csv" "$W/data/prijs/uur.csv" && ok "dag met $2 uur: beide bronnen gelijk" || no "dag met $2 uur" "$n; $(diff $W/ez.csv $W/data/prijs/uur.csv | head -4)"; done
at "2026-12-22 14:30"; echo 2026-12-23 > "$W/MORGEN"; rm -f "$W/data/prijs/uur.csv"; R p_fetch; R p_hist; eq "$(wc -l < $W/data/prijs/uur.csv)" $((37*24)) "geschiedenis van 35 dagen aangevuld"
: > "$W/send.log"; rm -f "$W/data/prijs/gemeld"; R prijs_tick; R prijs_tick
eq "$(cat $W/send.log)" "Stroomprijs morgen|Goedkoopst: 12:00-15:00 (gemiddeld € 0,13). Duurst: 18:00 (€ 0,49). Onder € 0,20: 11:00-15:00. Marktprijs onder nul: 12:00-14:00. Terugleveren levert dan niets op of kost geld." "één bericht per dag met de goedkope uren van morgen"
echo '1,0.02,,0.01,0,0.01,0,0.06,,1' > "$W/data/prijs.csv"; sed -i 's/,-0.0[12]000/,0.05000/' "$W/data/prijs/uur.csv"; eq "$(R 'p_text $(( $(date +%s) - $(p_sec) + 86400 ))')" "" "niets bijzonders: geen bericht"
echo '0,0,,0,0,0.2,0,0,,0' > "$W/data/prijs.csv"; : > "$W/prijs.log"; at "2026-12-24 15:00"; R prijs_tick; eq "$(cat $W/prijs.log)" "" "uurprijzen uit: er wordt niets opgevraagd"

echo "Slim schakelen op zonnestroom"
printf '127.0.0.1:8311,HWE-SKT,Boiler\n127.0.0.1:8312,HWE-SKT,Droger\n127.0.0.1:8313,HWE-SKT,Accu\n' > "$W/data/hw-devs.csv"; printf 'HW_ON=1\nHW_IP="127.0.0.1:1"\nHW_INJ=0\n' > "$W/data/hw.conf"
cat > "$W/data/slim.csv" <<X
r1,1,zon,hw,127.0.0.1:8311,Boiler,1000,5,100,5,15,0,2400
r2,1,zon,hw,127.0.0.1:8312,Droger,500,3,100,5,10,0,2400
X
at "2026-12-22 12:00"; net -400; loop 10; eq "$(sk)" 000 "te weinig overschot: niets aan"
net -1200; loop 3; eq "$(sk)" 000 "overschot nog geen vijf minuten: wachten"; net 50; loop 1; net -1200; loop 4; eq "$(sk)" 010 "onderbroken overschot telt opnieuw; Droger (3 min) aan"
loop 2; eq "$(sk)" 010 "na het aanzetten opnieuw meten voor de volgende"; loop 6; eq "$(sk)" 110 "nog steeds genoeg over: ook de Boiler aan"
net 300; loop 4; eq "$(sk)" 110 "kort van het net: nog aan"; loop 4; eq "$(sk)" 100 "te lang van het net: laagste voorrang (Droger) eerst uit"
loop 3; eq "$(sk)" 100 "daarna eerst opnieuw meten"; loop 14; eq "$(sk)" 000 "nog steeds tekort: ook de Boiler uit"
eq "$(cat $W/sk.log)" "2+ 1+ 2- 1- " "geen overbodige schakelopdrachten"
net -3000; echo 1 > "$W/sk1"; loop 6; eq "$(sk)" 110 "Boiler stond al aan"; net 900; loop 40; eq "$(sk)" 100 "wat jij zelf aanzet, blijft aan"
echo 0 > "$W/sk1"; net -3000; loop 7; net -1200; loop 7; eq "$(sk)" 110 "beide aan"; echo 0 > "$W/sk1"; loop 6; eq "$(sk)" 010 "met de hand uitgezet: blijft uit"
[ -s "$W/run/tpwa-slim/r1.pauze" ] && grep -q "met de hand uitgezet" "$W/data/slim.log" && ok "regel wacht vier uur" || no "pauze"
loop 244; eq "$(sk)" 110 "na vier uur doet de regel weer mee"
: > "$W/watt"; loop 9; eq "$(sk)" 000 "geen meterstand: na vijf minuten alles uit"
net -3000; loop 12; eq "$(sk)" 110 "meter terug: weer aan"; rm -rf "$W/run/tpwa-slim"; net 500; loop 18; eq "$(sk)" 000 "na een herstart van de Toon weet de regel nog wat hij aanzette"
net -3000; loop 12; touch "$W/sk1_slot"; : > "$W/send.log"; sed -i 's/^r1,1/r1,0/' "$W/data/slim.csv"; loop 6; eq "$(sk)/$(grep -c "Boiler uitzetten lukt niet" $W/send.log)" "110/1" "uitzetten lukt niet: blijft proberen, één melding"; rm -f "$W/sk1_slot"; loop 1; eq "$(sk)" 010 "zodra het kan gaat hij alsnog uit"
sed -i 's/,0,2400$/,1100,1500/; s/^r1,0/r1,1/' "$W/data/slim.csv"; at "2026-12-22 14:40"; loop 15; eq "$(sk)" 110 "binnen het tijdvak"; loop 6; eq "$(sk)" 000 "tijdvak voorbij: uit"
touch "$W/sk1_weg"; at "2026-12-23 12:00"; loop 8; eq "$(sk)" 010 "onbereikbare stekker houdt de rest niet op"; rm -f "$W/sk1_weg"; echo 0 > "$W/sk2"; rm -f "$W"/data/slim-aan/*

echo "Slim schakelen met de Toon-meter en Z-Wave"
echo HW_ON=0 > "$W/data/hw.conf"
Z='{"dev_4.4":{"uuid":"m1","name":"a","type": "elec_delivered_nt","CurrentElectricityFlow":"0.00"},"dev_4.5":{"uuid":"m2","type": "elec_received_nt","CurrentElectricityFlow":"1450.00"},"dev_4.6":{"uuid":"m3","type": "elec_delivered_lt","CurrentElectricityFlow":"NaN"},"dev_4.1":{"uuid":"m4","type": "gas","CurrentGasFlow":"120"}}'
mkdir -p "$W/run/tpm"; echo "$Z" | sed 's/},/}\n/g' > "$W/run/tpm/zw"; eq "$(R net_w)" -1450 "teruglevering uit de meetadapter (elec_received)"
rm -f "$W/run/tpm/zw"; [ -n "$(R net_w)" ] && ok "anders uit GetCurrentUsage: $(R net_w) W" || no "net_w GetCurrentUsage"
curl -s "$TOON_URL/hdrv_zwave?action=getDevices.json" | sed 's/},/}\n/g' > "$W/run/tpm/zw"; U=$(grep -o '"uuid": *"[^"]*","name": *"[^"]*","type": *"NAS_WR01ZE"' "$W/run/tpm/zw" | head -1 | cut -d'"' -f4)
A0=$(R "sl_state zw $U"); R "sl_switch zw $U $((1-A0))" && curl -s "$TOON_URL/hdrv_zwave?action=getDevices.json" | sed 's/},/}\n/g' > "$W/run/tpm/zw"; eq "$(R "sl_state zw $U")" "$((1-A0))" "Z-Wave-stekker schakelen en stand lezen"
R "sl_switch hw 10.0.0.9 1" && no "vreemd adres" || ok "alleen sockets die in de app staan"

echo "Slim schakelen op prijs"
printf 'HW_ON=1\nHW_IP="127.0.0.1:1"\n' > "$W/data/hw.conf"; echo '1,0.02,,0.01,0,0.20,0,0.06,,1' > "$W/data/prijs.csv"; at "2026-12-22 14:30"; rm -f "$W/data/prijs/uur.csv"; R p_fetch; : > "$W/sk.log"
uren() { R "sl_plan $1 $2 $3 $4 plan; echo" | tr ',' '\n' | while read -r e; do [ -n "$e" ] && /usr/bin/date -d @$e +%d.%H; done | tr '\n' ' '; }
at "2026-12-22 08:00"; eq "$(uren goedkoop 4 0 2400)" "22.11 22.12 22.13 22.14 " "goedkoopste vier uren van vandaag"
eq "$(uren goedkoop 3 2200 700)" "23.02 23.03 23.04 " "tijdvak over middernacht: volgende nacht"
eq "$(uren blok 3 0 1000)" "22.02 22.03 22.04 " "drie uur achter elkaar"; eq "$(uren onder 0.15 0 2400)" "22.12 22.13 " "alle uren onder € 0,15"
at "2026-12-22 23:30"; eq "$(R "sl_plan goedkoop 3 2200 700")" "0 $(/usr/bin/date -d 'TZ="Europe/Amsterdam" 2026-12-22 22:00' +%s)" "tijdvak begon om 22:00; nu nog niet goedkoop"
cat > "$W/data/slim.csv" <<X
r1,1,goedkoop,hw,127.0.0.1:8311,Boiler,3,5,100,5,15,2200,700
r2,1,blok,hw,127.0.0.1:8312,Droger,2,5,100,5,15,0,2400
r3,1,onder,hw,127.0.0.1:8313,Accu,0.15,5,100,5,15,0,2400
X
at "2026-12-22 23:55"; net 100; loop 10; eq "$(sk)" 000 "duur uur: alles uit"
rm -f "$W/data/slim-aan"/*; for h in 01:50:000 02:01:100 03:30:100 04:50:100 05:01:000 11:50:000 12:03:011 13:30:011 14:03:000 20:00:000; do IFS=: read -r a b c <<< "$h"; at "2026-12-23 $a:$b"; loop 3; [ "$(sk)" = $c ] || no "om $a:$b" "$(sk) verwacht $c"; done; ok "een dag lang op de juiste uren aan en uit"
eq "$(cat $W/sk.log)" "1+ 1- 2+ 3+ 3- 2- " "elk apparaat precies één keer aan en uit"
at "2026-12-25 12:30"; loop 3; eq "$(sk)" 000 "geen prijzen bekend: niets aanzetten"

echo "cgi-bin/slim"
T=0123456789abcdef0123456789abcdef; echo $T > "$W/data/token"; sed "s#__DIR__#$ROOT/public#" public/cgi-slim.sh > "$W/slim"; : > "$W/data/slim.csv"; at "2026-12-22 14:30"; echo 999999 > "$W/run/tpm.pid"
C() { env PATH="$W/bin" QUERY_STRING="$1&tok=${2:-$T}" sh -c "mon_start() { :; }; . $W/slim" | sed 1,4d; }
sed -i 's/^check_access$/check_access; mon_start() { :; }/' "$W/slim"
J() { $NODE -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>{try{const j=JSON.parse(s);console.log(eval(process.argv[1]))}catch(e){console.log('ONGELDIG '+e.message+' '+s.slice(0,200))}})" "$1"; }
C op=regels fout | grep -q '"ok":false' && ok "zonder token geen toegang" || no "token"
rm -rf "$W/data/prijs" "$W/data/prijs.csv" "$W/run/tpwa-slim"; eq "$(C op=prijs_get | J 'j.ok+" "+j.on+" "+Object.keys(j.uur).length+" "+j.ebjaar[2027]')" "true false 0 0.1065" "prijs_get zonder instellingen"
eq "$(C 'op=prijs_set&aan=1&opslag=0%2C021&eb=&aftrek=0.01&btw=1&limiet=0.18&dag=1&gopslag=0.06&geb=&vast=1.05' | J 'j.ok+" "+j.on+" "+(j.prijzen>=48)')" "true true true" "prijs_set haalt meteen de prijzen op"
eq "$(C op=prijs_get | J '[j.on,j.opslag,j.eb,j.aftrek,j.btw,j.limiet,j.dag,j.gopslag,j.vast,Object.keys(j.gas).length].join("|")')" "true|0.021||0.01|1|0.18|1|0.06|1.05|1" "prijs_get leest alles terug (komma wordt punt)"
for q in "aan=2" "aan=1&opslag=5" "aan=1&eb=abc" "aan=1&limiet=1%0A1,1" "aan=1&vast=%24(id)"; do C "op=prijs_set&$q" | grep -q '^{"ok":false,.*}$' || no "prijs_set weigert $q" "$(C "op=prijs_set&$q")"; done; grep -q '^1,0.021,,0.01,1,0.18,1,0.06,,1.05$' "$W/data/prijs.csv" && ok "prijs_set weigert onzin en laat de instellingen staan" || no "prijs.csv" "$(cat $W/data/prijs.csv)"
H=127.0.0.1%3A8311
eq "$(C "op=regel_set&soort=zon&type=hw&dev=$H&name=Boiler%2C%22x%22&p1=1500" | J j.id)" r1 "regel_set: nieuwe regel"
eq "$(cat $W/data/slim.csv)" "r1,1,zon,hw,127.0.0.1:8311,Boiler  x,1500,5,100,5,15,0,2400" "standaardwaarden, komma's en aanhalingstekens uit de naam"
C "op=regel_set&soort=goedkoop&type=hw&dev=$H&name=B&p1=3&van=2200&tot=0700" | grep -q r2 && C "op=regel_op&id=r2" | grep -q true && eq "$(cut -d, -f1 $W/data/slim.csv | tr '\n' ' ')" "r2 r1 " "voorrang verhogen"
for q in "soort=zon&type=hw&dev=1.2.3.4&p1=500" "soort=zon&type=hw&dev=$H&p1=10" "soort=zon&type=zw&dev=a%3Bb&p1=500" "soort=blok&type=hw&dev=$H&p1=9&van=2200&tot=600" "soort=onder&type=hw&dev=$H&p1=x" "soort=raar&type=hw&dev=$H&p1=1" "id=r9&soort=zon&type=hw&dev=$H&p1=500" "soort=zon&type=hw&dev=$H&p1=500&van=1260" "soort=zon&type=hw&dev=$H&p1=500%0Ar7,1"; do C "op=regel_set&$q" | grep -q '"ok":false' || no "regel_set weigert $q" "$(C "op=regel_set&$q")"; done; eq "$(wc -l < $W/data/slim.csv)" 2 "regel_set weigert ongeldige regels"
echo 0 > "$W/sk1"; date=$(cat "$KLOK"); mkdir -p "$W/data/slim-aan"; echo $date > "$W/data/slim-aan/r1"; echo 1 > "$W/sk1"
eq "$(C op=regels | J 'j.regels.map(r=>r.id+":"+(r.sinds>0)+":"+r.plan.length+":"+r.name).join(" ")')" "r2:false:3:B r1:true:0:Boiler  x" "regels: toestand en geplande uren"
C "op=regel_set&id=r1&aan=0&soort=zon&type=hw&dev=$H&name=Boiler&p1=800" | grep -q true; eq "$(cat $W/sk1)/$(ls $W/data/slim-aan)/$(grep -c '^r1,0,zon,hw,127.0.0.1:8311,Boiler,800,' $W/data/slim.csv)" "0//1" "regel uitzetten zet ook het apparaat uit"
echo $date > "$W/data/slim-aan/r1"; echo 1 > "$W/sk1"; touch "$W/sk1_slot"; C "op=regel_del&id=r1" | grep -q 'kan nu niet' && grep -q ^r1 "$W/data/slim.csv" && ok "verwijderen wacht tot het apparaat uit is" || no "regel_del vergrendeld"; rm -f "$W/sk1_slot"
C "op=regel_del&id=r1" | grep -q true; eq "$(cat $W/sk1)/$(cut -d, -f1 $W/data/slim.csv)" "0/r2" "regel verwijderen"
eq "$(C op=log | J 'j.log.includes("regel verwijderd")')" true "log"
C op=reboot | grep -q "niet toegestaan" && ok "onbekende opdracht geweigerd" || no "onbekende op"
echo; echo "$PASS geslaagd, $FAILN mislukt"; [ $FAILN -eq 0 ]
