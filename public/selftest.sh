#!/bin/sh
# Zelftest: controleert op de Toon zelf, met de echte BusyBox van de Toon, of de app kan werken.
#   sh selftest.sh            leesbaar overzicht            (exit 0 = goed, 1 = waarschuwingen, 2 = fout)
#   sh selftest.sh json       hetzelfde als JSON (voor de app: Menu > Over deze app > Zelftest)
#   sh selftest.sh kritiek    alleen wat de app breekt (install.sh draait dit na een update; bij een fout
#                             zet install.sh de vorige versie terug)
#   sh selftest.sh offline    alleen bestanden, syntaxis, programma's en rekenfuncties: om een nieuwe versie
#                             vóór het installeren op een echte Toon te testen (test/toon-echt.sh)
# Leest alleen; zet niets aan of uit op de Toon. Het laatste resultaat staat in $DATA/selftest.json.
DIR="$(cd "$(dirname "$0")" && pwd -P)"
DATA=${TPWA_DATA:-/mnt/data/toon-pwa}; RUN=${TPWA_RUN:-/tmp}; INITTAB=${TPWA_INITTAB:-/etc/inittab}
[ -z "$TZ" ] && [ "$(date +%z)" = +0000 ] && { TZ=CET-1CEST,M3.5.0,M10.5.0/3; export TZ; }   # zie cgi-common.sh
TOON=${TOON_LOCAL:-http://127.0.0.1}; MODE=${1:-tekst}
PORT=$(sed -n 's/.*updPort: *\([0-9]*\).*/\1/p' "$DIR/config.js" 2>/dev/null); PORT=${PORT:-8099}
NC=0; NW=0; ITEMS=""; TXT=""
# r <id> <kritiek|waarschuwing|info> <0=goed|1=mis> <tekst>
r() {
  t=$(printf '%s' "$4" | tr '\n\r\t"\\' '     ')
  if [ "$3" = 0 ]; then s=ok; else s=mis; [ "$2" = kritiek ] && NC=$((NC + 1)); [ "$2" = waarschuwing ] && NW=$((NW + 1)); fi
  ITEMS="$ITEMS${ITEMS:+,}{\"id\":\"$1\",\"niveau\":\"$2\",\"ok\":$([ "$3" = 0 ] && echo true || echo false),\"tekst\":\"$t\"}"
  case "$s:$2" in ok:*) m="  ok  " ;; mis:kritiek) m=" FOUT " ;; mis:waarschuwing) m="  let " ;; *) m="  --  " ;; esac
  TXT="$TXT$m $4
"
}

# ---- kritiek: zonder dit werkt de app niet ----
MIS=""; for f in index.html sw.js config.js cgi-common.sh hw-common.sh slim-common.sh toon-monitor.sh reinstall.sh update-server.sh install.sh selftest.sh rollback.sh klimaat-common.sh cgi-klimaat.sh cgi-app.sh cgi-bxt.sh cgi-ts.sh cgi-hw.sh cgi-slim.sh push-common.sh thuis-common.sh waak-common.sh vakantie-common.sh cgi-gezin.sh cgi-push.sh cgi-thuis.sh cgi-waak.sh cgi-vakantie.sh poortwachter.sh; do
  [ -s "$DIR/$f" ] || MIS="$MIS $f"; done
r bestanden kritiek "$([ -z "$MIS" ] && echo 0 || echo 1)" "$([ -z "$MIS" ] && echo "Alle bestanden van de app aanwezig" || echo "Ontbreekt:$MIS")"

# syntaxis van elk script met de sh van deze Toon (BusyBox), zonder het uit te voeren
BAD=""; for f in "$DIR"/*.sh; do sh -n "$f" 2>/dev/null || BAD="$BAD ${f##*/}"; done
for f in "$DATA"/www8099/cgi-bin/*; do [ -f "$f" ] && [ ! -L "$f" ] && { sh -n "$f" 2>/dev/null || BAD="$BAD cgi-bin/${f##*/}"; }; done
r syntaxis kritiek "$([ -z "$BAD" ] && echo 0 || echo 1)" "$([ -z "$BAD" ] && echo "Alle scripts zijn geldig voor de sh van deze Toon" || echo "Syntaxfout in:$BAD")"

# programma's die de scripts nodig hebben ('type': 'command' bestaat niet in de sh van BusyBox 1.27.2)
MIS=""; for c in curl awk sed grep tr cut date dd md5sum sha256sum tar gunzip sort head tail wc mktemp; do type "$c" >/dev/null 2>&1 || MIS="$MIS $c"; done
r programmas kritiek "$([ -z "$MIS" ] && echo 0 || echo 1)" "$([ -z "$MIS" ] && echo "Benodigde programma's aanwezig (curl, awk, sed, sha256sum, ...)" || echo "Ontbreekt op de Toon:$MIS")"

# de hulpfuncties uit cgi-common.sh echt laten rekenen, met deze awk/sed/tr. Elke mislukte controle
# schrijft één woord naar stdout; alleen die tellen.
F=$( (
  QUERY_STRING='a=1&tekst=caf%C3%A9+%22x%22%0Ay&b='; DATA=$RUN/tpwa-selftest-leeg
  . "$DIR/cgi-common.sh" 2>/dev/null || { echo laden; exit; }
  [ "$(arg a)" = 1 ] || echo arg
  [ "$(dec "$(arg tekst)")" = 'café "x" y' ] || echo dec
  int 12 1 20 && ! int 21 1 20 && ! int 1x 0 9 || echo int
  dcm 1.5 0 2 && ! dcm 2.5 0 2 || echo dcm
  [ "$(printf 'a"b\\c\n' | json)" = 'a\"b\\c' ] || echo json
  [ "$(run_to 3 sh -c 'echo klaar')" = klaar ] || echo run_to
  run_to 1 sleep 5; [ $? -ne 0 ] || echo run_to-tijd
  # stooklijn en voorverwarmen: rekenen met de awk van deze Toon (lege instellingen in een tijdelijke map)
  DATA=$RUN/tpwa-selftest-kl; TPWA_RUN=$DATA; mkdir -p "$DATA"
  . "$DIR/klimaat-common.sh" 2>/dev/null || { echo klimaat-laden; exit; }
  [ "$(stook_doel 6.8) $(stook_doel -15) $(stook_doel 25)" = "43 60 30" ] || echo stooklijn
  [ "$(vv_factor 5)" = 100 ] || echo vv_factor
  k_to 1 sleep 5; [ $? = 124 ] || echo k_to
  [ "$(printf '%s' "<a><b>7</b></a>" | sed -n 's/.*<b>\([^<]*\)<\/b>.*/\1/p')" = 7 ] || echo xml
  # versie 4: uitleg van de kosten, ketelwacht en wie er thuis is, met een verzonnen maand waarvan het antwoord vaststaat
  . "$DIR/hw-common.sh"; . "$DIR/slim-common.sh"; . "$DIR/thuis-common.sh"; . "$DIR/waak-common.sh"; . "$DIR/vakantie-common.sh"; . "$DIR/push-common.sh" || { echo vier-laden; exit; }
  awk 'BEGIN{for(i=1;i<=20;i++){b=i%5;printf "202701%02d,2000,2000,%d,%d,8000,0,%.3f,2,300,15,20,1.6\n",i,b,2000+500*(18-b),(2000+500*(18-b))*0.0015}print "20270121,2000,2000,-8,15000,8000,0,22.5,2,300,15,20,1.6"}' > "$WD"
  case "$(uitleg "")" in *'"helling":500.0'*'"weer":7.500'*'"gas":0.000'*) ;; *) echo uitleg ;; esac
  [ "$(ketel_kijk | cut -d'|' -f2 | tr '\n' ' ')" = "ok ok ok " ] || echo ketelwacht
  for i in 1 2 3 4; do echo "$(( $(date +%s) - i * 604800 )),$(date +%w),$((1040 + i * 5))"; done > "$THG"; [ "$(th_gewoon)" = 1050 ] || echo thuis
  pu_ok https://fcm.googleapis.com/fcm/send/abcdefgh:ij && ! pu_ok https://192.168.1.1/fcm.googleapis.com/abcdefgh || echo push-adres
  rm -rf "$DATA"
) 2>/dev/null | tr '\n' ' ' | sed 's/ *$//')   # alleen de eigen foutwoorden tellen; stderr (bijv. 'Terminated' na het afbreken van sleep) niet
r functies kritiek "$([ -z "$F" ] && echo 0 || echo 1)" "$([ -z "$F" ] && echo "Hulpfuncties rekenen goed met de BusyBox van deze Toon" || echo "Hulpfunctie geeft een fout antwoord: $F")"

# de app-diensten op poort 8099 (tpwa-httpd) geven antwoord, met het token
TOK=$(cat "$DATA/token" 2>/dev/null); A=""
if [ "$MODE" != offline ]; then
  for i in 1 2 3 4 5; do A=$(curl -s -m 4 "http://127.0.0.1:$PORT/cgi-bin/bxt?op=ping&tok=$TOK"); case "$A" in *pong*) break ;; esac; sleep 2; done
  case "$A" in *pong*) r diensten kritiek 0 "App-diensten op poort $PORT geven antwoord" ;; *) r diensten kritiek 1 "App-diensten op poort $PORT geven geen antwoord" ;; esac
fi

if [ "$MODE" = tekst ] || [ "$MODE" = json ]; then
  # ---- waarschuwingen: de app werkt, maar iets ontbreekt of loopt niet ----
  okt() { grep -qE '^[0-9a-f]{32}$' "$1" 2>/dev/null && ! grep -q d41d8cd98f00b204e9800998ecf8427e "$1"; }
  okt "$DATA/token" && cmp -s "$DATA/token" "$DIR/tpwa.token"; r token waarschuwing $? "Toegangstoken geldig en voor de app leesbaar"
  P=$(cat "$RUN/tpm.pid" 2>/dev/null); { [ -n "$P" ] && kill -0 "$P" 2>/dev/null; }; r bewaking waarschuwing $? "Bewaking (toon-monitor) draait"
  L=${LOG:-/tmp/toon-climate.log}; AGE=999999; [ -f "$L" ] && AGE=$(( $(date +%s) - $(date -r "$L" +%s 2>/dev/null || echo 0) ))
  [ $AGE -lt 600 ]; r klimaatlog waarschuwing $? "Klimaatlog bijgewerkt (de laatste $(( AGE < 99999 ? AGE / 60 : 9999 )) min geleden)"
  grep -q "^tpwa:.*boot-update.sh" "$INITTAB" 2>/dev/null; r opstart waarschuwing $? "Start vanzelf bij het opstarten (inittab)"
  WN=$(cat "$DATA/webname" 2>/dev/null | tr -cd 'A-Za-z0-9_-'); W=${TPWA_ROOT:-}/qmf/www/${WN:-pwa}
  [ "$(readlink "$W" 2>/dev/null)" = "$DIR" ]; r webadres waarschuwing $? "Webadres /${WN:-pwa}/ wijst naar deze app"
  J=$(curl -s -m 8 "$TOON/happ_thermstat?action=getThermostatInfo")
  case "$J" in *currentTemp*) r thermostaat waarschuwing 0 "Thermostaat van de Toon geeft antwoord" ;; *) r thermostaat waarschuwing 1 "Thermostaat van de Toon geeft geen antwoord" ;; esac
  B=${BXT_BIN:-/qmf/bin/bxt}; [ -x "$B" ] || B=/HCBv2/bin/bxt; [ -x "$B" ]; r bxt waarschuwing $? "BoxTalk (bxt) voor ketelinstellingen aanwezig"
  [ "$(date +%s)" -gt 1760000000 ]; r klok waarschuwing $? "Klok van de Toon staat goed ($(date '+%d-%m-%Y %H:%M'))"
  D=$(df -k "$DATA" 2>/dev/null | awk 'NR>1{v=$(NF-2)} END{print int(v/1024)}'); [ "${D:-0}" -ge 20 ]; r opslag waarschuwing $? "Vrije opslag op /mnt/data: ${D:-?} MB"
  M=$(awk '/^MemAvailable:/{a=$2} /^MemFree:/{f=$2} END{print int((a?a:f)/1024)}' /proc/meminfo 2>/dev/null); [ "${M:-0}" -ge 15 ]; r geheugen waarschuwing $? "Vrij geheugen: ${M:-?} MB"
  ( . "$DIR/cgi-common.sh"; hulp && "$HB" sleutel "$RUN/tpwa-selftest.k" >/dev/null 2>&1; x=$?; rm -f "$RUN/tpwa-selftest.k"; exit $x ); r hulp waarschuwing $? "Hulpprogramma voor meldingen en aanwezigheid werkt"
  ( sh "$DIR/poortwachter.sh" ping ); r poort waarschuwing $? "Rechten voor gezinsleden: $(grep -q '^AAN=1$' "$DATA/gezin.conf" 2>/dev/null && echo "poortwachter draait" || echo "staan uit")"
  # ---- info ----
  BB=$(busybox 2>&1 | sed -n 's/^BusyBox \(v[0-9.]*\).*/\1/p' | head -n1)
  r busybox info 0 "BusyBox ${BB:-onbekend}$(type command >/dev/null 2>&1 || echo ", zonder 'command' (de scripts gebruiken het niet)")"
  V=$(cat "$DATA/app-vorige/version.txt" 2>/dev/null)
  r vorige info 0 "$([ -n "$V" ] && echo "Vorige versie $V bewaard (terugzetten kan)" || echo "Geen vorige versie bewaard")"
fi

OK=true; RC=0; [ $NW -gt 0 ] && RC=1; [ $NC -gt 0 ] && { OK=false; RC=2; }
OUT="{\"ok\":$OK,\"fouten\":$NC,\"waarschuwingen\":$NW,\"modus\":\"$MODE\",\"versie\":\"$(cat "$DIR/version.txt" 2>/dev/null)\",\"tijd\":$(date +%s),\"items\":[$ITEMS]}"
{ [ "$MODE" = tekst ] || [ "$MODE" = json ]; } && { echo "$OUT" > "$DATA/selftest.json.t" 2>/dev/null && mv "$DATA/selftest.json.t" "$DATA/selftest.json"; }
if [ "$MODE" = json ]; then echo "$OUT"
else
  printf '%s' "$TXT"
  if [ $NC -gt 0 ]; then echo "Zelftest: $NC fout(en), $NW waarschuwing(en)"; elif [ $NW -gt 0 ]; then echo "Zelftest: geen fouten, $NW waarschuwing(en)"; else echo "Zelftest: alles goed"; fi
fi
exit $RC
