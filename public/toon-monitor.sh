#!/bin/sh
# Draait op de Toon (gestart door boot-update.sh). Elke minuut:
# - logt de thermostaat (voor de opwarmschatting in de app),
# - stuurt meldingen via ntfy: ketelfout, ketelmodule, kou, snelle daling, lage CV-druk,
#   rookmelder (alarm, batterij, sabotage, verbinding) en meetmodule weg,
# - zet een Boost uit de app op tijd terug (ook als niemand de app open heeft),
# - maakt dagelijks een back-up van de configuratie, werkt Tailscale bij en waarschuwt voor key expiry,
# - haalt de stroomprijzen op (dynamisch contract) en schakelt stekkers op zonnestroom of goedkope uren,
# - meldt 's nachts mogelijke waterlekkage (ToonWater) en stuurt op zondagavond een weekrapport,
# - iedereen weg: verwarming op Weg, en terug als er iemand thuiskomt (thuis-common.sh),
# - elke dag een regel voor de uitleg van de kosten en de ketelwacht (waak-common.sh), en de vakantiewacht,
# - stooklijn: maximale aanvoertemperatuur volgens de buitentemperatuur (alleen met OpenTherm), en
#   slim voorverwarmen met de geleerde opwarmsnelheid en de weersverwachting (klimaat-common.sh).
# Elke soort melding staat aan of uit met NOTIFY_<SOORT>=1/0 (in te stellen in de app, Menu > Meldingen).
# Instellingen: /mnt/data/toon-pwa/notify.conf (voorbeeld: notify.conf.example in de app-map).
DIR="$(cd "$(dirname "$0")" && pwd -P)"; DATA=${TPWA_DATA:-/mnt/data/toon-pwa}; mkdir -p "$DATA"
[ -f "$DIR/notify.conf" ] && [ ! -f "$DATA/notify.conf" ] && mv "$DIR/notify.conf" "$DATA/notify.conf"
. "$DIR/cgi-common.sh"   # tijdzone, en hulp(): het eigen hulpprogramma
TOON=${TOON_URL:-http://127.0.0.1}; LOG=${LOG:-/tmp/toon-climate.log}; PERS=${PERS:-/mnt/data/toon-pwa-climate.log}
SLEEP=${SLEEP:-60}; MAXLOOPS=${MAXLOOPS:-0}
# Meldingsinstellingen: elke ronde opnieuw lezen, zodat een wijziging in de app meteen geldt.
ENV_NTFY=${NTFY_URL:-}
loadconf() {
  NTFY_URL=$ENV_NTFY; LOW_TEMP=800; DROP=150; LOW_PRESSURE=1.0; LOW_BATTERY=20
  for k in SMOKE PRESSURE COLD DROPN BOILER METER WATER WEEKLY TS PRICE SLIM THUIS WACHT VAK; do eval "NOTIFY_$k=1"; done
  [ -f "$DATA/notify.conf" ] && . "$DATA/notify.conf"
}
loadconf
VER=$(cat "$DIR/version.txt" 2>/dev/null)
# on SOORT: staat dit aan? Onthoudt ook over welke soort het gaat, zodat elke telefoon zelf kan kiezen (push-common.sh)
SK=""
on() { SK=$1; eval "[ \"\${NOTIFY_$1}\" = 1 ]"; }
PID=${PID:-${TPWA_RUN:-/tmp}/tpm.pid}; ST=${ST:-${TPWA_RUN:-/tmp}/tpm}
[ -f "$PID" ] && kill -0 "$(cat "$PID")" 2>/dev/null && exit 0
echo $$ > "$PID"; echo "$VER" > "${PID%.pid}.ver"; trap 'rm -f "$PID"' EXIT
mkdir -p "$ST"; ln -sf "$LOG" "$DIR/climate.log" 2>/dev/null
[ -s "$PERS" ] && [ ! -s "$LOG" ] && cp "$PERS" "$LOG"
val() { echo "$J" | sed -n "s/.*\"$1\":\"\\([^\"]*\\)\".*/\\1/p"; }
fld() { echo "$1" | sed -n "s/.*\"$2\": *\"\\{0,1\\}\\([^\",}]*\\)\"\\{0,1\\}.*/\\1/p" | head -n1; }
# send titel tekst [ntfy-acties] [prioriteit 1-5] [tags] [pagina]: ook vastgelegd in notify.log (Menu > Logboek).
# Prioriteit 5 (rookalarm) gaat in ntfy ook af als de telefoon op stil staat (als dat daar aan staat).
send() {
  echo "$(date '+%F %T') $1: $2" >> "$DATA/notify.log"; [ $(wc -l < "$DATA/notify.log") -gt 300 ] && { tail -n 200 "$DATA/notify.log" > "$DATA/notify.log.t"; mv "$DATA/notify.log.t" "$DATA/notify.log"; }
  PG=$6; PS=0; push_stuur "$1" "$2" "$SK" "${4:-3}" "$PG" || PS=1
  [ $PS = 1 ] && [ "${4:-3}" -ge 4 ] && { sleep 5; push_stuur "$1" "$2" "$SK" "$4" "$PG" && PS=0; }
  [ -n "$NTFY_URL" ] || { [ $PS = 0 ] || { echo "$(date '+%F %T') (versturen mislukt)" >> "$DATA/notify.log"; return 1; }; return 0; }
  A3=$3; P4=${4:-3}; T5=$5; M2=$2
  set -- -H "Title: $1" -H "Priority: $P4"; [ -n "$A3" ] && set -- "$@" -H "Actions: $A3"; [ -n "$T5" ] && set -- "$@" -H "Tags: $T5"
  # belangrijke meldingen: tot drie keer proberen (bijv. bij een korte wifi-storing)
  R=1; [ "$P4" -ge 4 ] && R=3
  while [ $R -gt 0 ]; do
    curl -s -f -m 15 "$@" --data-raw "$M2" "$NTFY_URL" >/dev/null 2>&1 && return 0
    curl -s -f -m 15 --cacert "$DIR/cacert.pem" "$@" --data-raw "$M2" "$NTFY_URL" >/dev/null 2>&1 && return 0
    R=$((R - 1)); [ $R -gt 0 ] && sleep 5
  done
  echo "$(date '+%F %T') (versturen via ntfy mislukt)" >> "$DATA/notify.log"; [ $PS = 0 ] && [ -s "$DATA/push.csv" ]   # kwam het wel aan op de telefoons, dan niet nog eens
}
# basisadres van de Toon via Tailscale (voor actieknoppen in meldingen); leeg zonder Tailscale.
# Actieknoppen gebruiken alleen de gewone Toon-API (geen token): het token gaat nooit via ntfy.
tsbase() { sed -n 's/.*"ts":"\(https:\/\/[^"/]*\)\/.*/\1/p' "$DATA/tile.json" 2>/dev/null; }
cool() { f="$ST/$1"; now=$(date +%s); last=$(cat "$f" 2>/dev/null || echo 0); [ $((now - last)) -ge "$2" ] || return 1; echo "$now" > "$f"; }
# chg naam waarde [beginwaarde]: true als de waarde anders is dan de vorige keer. Met beginwaarde
# (de normale toestand) wordt ook een afwijking bij de allereerste meting gemeld.
chg() { f="$ST/$1"; [ -f "$f" ] || echo "${3:-$2}" > "$f"; old=$(cat "$f"); [ "$old" != "$2" ] || return 1; echo "$2" > "$f"; return 0; }
fmt() { awk -v v="$1" 'BEGIN{printf "%.1f", v/100}' | tr . ,; }
lt() { awk -v a="$1" -v b="$2" 'BEGIN{exit !(a+0<b+0)}'; }

# Boost terugzetten (bestand van cgi-bin/bxt: einde doel delta oud-setpoint oud-programma oud-stand)
boost() {
  [ -f "$DATA/boost" ] || return 0
  read E N D SP PS AS < "$DATA/boost"; [ "$(date +%s)" -ge "$E" ] || return 0
  [ "$S" = "$N" ] || { rm -f "$DATA/boost"; return 0; }      # setpoint intussen met de hand veranderd: laten staan
  # pas vergeten als de Toon het aannam; anders de volgende minuut opnieuw (een Boost mag nooit blijven staan)
  boost_terug "$TOON" "$SP" "$PS" "$AS" && rm -f "$DATA/boost"; return 0
}

# Z-Wave: rookmelders en meetmodule
zwave() {
  rm -f "${ST:?}/zw"   # nooit met oude standen verder rekenen (slim schakelen leest dit bestand ook)
  Z=$(curl -s -m 10 "$TOON/hdrv_zwave?action=getDevices.json") || return 0
  [ -n "$Z" ] || return 0
  echo "$Z" | sed 's/},/}\n/g' > "$ST/zw"
  grep '"type": *"FGSD' "$ST/zw" | while read -r L; do
    NM=$(fld "$L" name); ID=$(fld "$L" uuid | tr -cd 'a-zA-Z0-9-')
    A=$(fld "$L" AlarmStatus); B=$(fld "$L" CurrentBatteryLevel); C=$(fld "$L" IsConnected); TP=$(fld "$L" TamperingDetected)
    on SMOKE || continue
    if [ -n "$A" ] && chg "sa_$ID" "$A" clear; then
      case "$A" in alarm) send "ROOKMELDER: ALARM" "Rookmelder $NM geeft alarm!" "" 5 "rotating_light,fire" || echo opnieuw > "$ST/sa_$ID" ;; testalarm) send "Rookmelder getest" "$NM: testalarm" ;; esac
    fi
    if echo "$B" | grep -qE '^[0-9]+$' && [ "$B" -lt "$LOW_BATTERY" ] && cool "sb_$ID" 86400; then send "Rookmelder: batterij bijna leeg" "$NM: batterij $B%"; fi
    if [ "$TP" = 1 ] && chg "st_$ID" 1 0; then send "Rookmelder: sabotage" "$NM is van de houder gehaald of geopend"; elif [ "$TP" = 0 ]; then chg "st_$ID" 0; fi
    if [ -n "$C" ] && chg "sc_$ID" "$C" 1 && [ "$C" = 0 ]; then send "Rookmelder: geen verbinding" "$NM is niet meer verbonden met de Toon"; fi
  done
  M=$(grep -E '"type": *"HAE_METER_v[0-9]+"' "$ST/zw" | head -n1)
  hw_conf
  if [ -n "$M" ] && on METER && [ "$HW_ON" != 1 ]; then C=$(fld "$M" IsConnected)
    if [ -n "$C" ] && chg meter "$C" 1; then
      if [ "$C" = 1 ]; then send "Toon" "Meetmodule weer verbonden"; else send "Toon: meetmodule" "De meetmodule (slimme meter) is niet meer verbonden"; fi
    fi
  fi
}

# CV-waterdruk: van de Boilerstatus-app, anders uit hcb_rrd
pressure() {
  P=""
  BV=${BOILERVALUES:-/var/volatile/tmp/boilervalues.txt}; [ -f "$BV" ] && P=$(sed -n 's/.*"boilerPressure": *\([0-9.]*\).*/\1/p' "$BV")
  if [ -z "$P" ]; then F=$(( $(date +%s) - 1800 ))
    P=$(curl -s -m 10 "$TOON/hcb_rrd?action=getRrdData&loggerName=thermstat_boilerChPressure&rra=30days&readableTime=0&nullForNaN=1&from=$F" | tr ',' '\n' | sed -n 's/.*: *\([0-9.][0-9.]*\).*/\1/p' | tail -n1)
  fi
  # laatste bron: de OpenTherm-tabel van de Toon (id 18, f8.8), alleen als de ketel die echt bijwerkt
  [ -n "$P" ] || P=$(curl -s -m 10 "$TOON/happ_thermstat?action=printTableInfo" | tr '}' '\n' | sed -n "s/.*'dataId':'18' *, *'value0':'\([0-9A-Fa-f][0-9A-Fa-f]\)' *, *'value1':'\([0-9A-Fa-f][0-9A-Fa-f]\)' *, *'updated':'\([1-9][0-9]*\)'.*/\1 \2/p" | head -n 1 | { read -r a b && [ -n "$b" ] && awk -v h=$((0x$a)) -v l=$((0x$b)) 'BEGIN{printf "%.2f", h+l/256}'; })
  [ -n "$P" ] || return 0
  lt 0 "$P" || return 0                        # 0 = geen meting
  druk_noteer "$P"; on PRESSURE || return 0
  if lt "$P" "$LOW_PRESSURE"; then cool pressure 21600 && send "Toon: CV-druk laag" "De waterdruk van de CV is $P bar. Vul bij tot ongeveer 1,5 bar."; fi
}

# Ketelstoring en ketelmodule uit de gegevens van het Toon-scherm zelf (BoxTalk). Nauwkeuriger dan
# errorFound: die is 255 als er niets is, maar kan ook bij een echte storing 255 zijn.
BXT=${BXT_BIN:-/qmf/bin/bxt}; [ -x "$BXT" ] || BXT=/HCBv2/bin/bxt
boilerfault() {
  on BOILER && [ -x "$BXT" ] || return 0
  # 2>&1: bxt op de Toon 2 schrijft het XML-antwoord naar stderr (met 2>/dev/null bleef X zonder gegevens)
  X=$("$BXT" -c -d :happ_thermstat -s specific1 -n GetDataSet -a dataSet -v thermostatInfo -r -w -1 2>&1 &
      p=$!; i=0; while kill -0 $p 2>/dev/null && [ $i -lt 8 ]; do sleep 1; i=$((i+1)); done; kill $p 2>/dev/null)
  xv() { printf '%s' "$X" | tr '\n' ' ' | sed -n "s/.*<$1>\([^<]*\)<\/$1>.*/\1/p"; }
  F=$(xv hasBoilerFault); C=$(xv boilerModuleConnected)
  if [ -n "$F" ] && chg bf "$F" 0; then
    if [ "$F" = 0 ]; then send "Toon" "Ketelstoring opgelost"; else send "Toon: ketelstoring" "De ketel meldt een storing (code op de Toon: $(xv errorFound)). Kijk op het display van de ketel." "" 4 warning; fi
  fi
  if [ -n "$C" ] && chg bm "$C" 1; then
    if [ "$C" = 0 ]; then send "Toon: ketelmodule" "De ketelmodule is niet meer verbonden: de Toon kan niet verwarmen." "" 4 warning; else send "Toon" "Ketelmodule weer verbonden"; fi
  fi
}

# De app-diensten (poort 8099) in de gaten houden: na twee keer geen antwoord opnieuw starten
PORT=$(sed -n 's/.*updPort: *\([0-9]*\).*/\1/p' "$DIR/config.js" 2>/dev/null); PORT=${PORT:-8099}; HF=0
watch8099() {
  [ -z "$TPWA_NOWATCH" ] || return 0
  if curl -s -m 5 "http://127.0.0.1:$PORT/cgi-bin/ts?op=ping" | grep -q '"ok"'; then HF=0; else HF=$((HF+1)); fi
  [ $HF -ge 2 ] && { HF=0; echo "$(date) geen antwoord op poort $PORT: opnieuw starten" >> "${TPWA_RUN:-/tmp}/toon-pwa-server.log"; sh "$DIR/update-server.sh" >/dev/null 2>&1; }
  # de poortwachter (rechten voor gezinsleden): zonder hem is de app buitenshuis niet te bereiken
  sh "$DIR/poortwachter.sh" ping || { echo "$(date) poortwachter weg: opnieuw starten"; sh "$DIR/poortwachter.sh" start; } >> "${TPWA_RUN:-/tmp}/toon-pwa-server.log" 2>&1
}

# één keer per dag: Tailscale bijwerken en waarschuwen als de Toon binnenkort opnieuw moet inloggen
daily() {
  D=$(date +%Y%m%d); [ "$(cat "$ST/daily" 2>/dev/null)" = "$D" ] && return 0; [ "$(date +%H)" -ge 10 ] || return 0
  echo "$D" > "$ST/daily"
  [ -x "$DATA/ts/bin/tailscale" ] || return 0
  sh "$DIR/tailscale.sh" update >/dev/null 2>&1
  K=$("$DATA/ts/bin/tailscale" --socket=${TPWA_RUN:-/tmp}/tailscaled.sock status --json --peers=false 2>/dev/null | tr -d '\n' | sed -n 's/.*"KeyExpiry": *"\([0-9T:-]*\)[^"]*".*/\1/p' | head -n1)
  if [ -n "$K" ] && on TS; then
    E=$(TZ=UTC date -d "$(echo "$K" | sed 's/T/ /')" +%s 2>/dev/null); [ -n "$E" ] || return 0
    L=$(( (E - $(date +%s)) / 86400 ))
    if [ $L -le 14 ] && cool keyexp 259200; then send "Toon: opnieuw inloggen nodig" "Over $L dagen vraagt Tailscale je Toon opnieuw in te loggen; daarna werkt de app buitenshuis niet. Voorkom het: open de app, Menu > Buitenshuis > Altijd verbonden blijven."; fi
  fi
}
# 's nachts (een keer, tussen 04:00 en 05:00): blijft er water stromen terwijl iedereen slaapt, dan mogelijk een lek
night() {
  on WATER || return 0; H=$(date +%H); [ "$H" = 04 ] || [ "$TPWA_FORCE" = night ] || return 0
  [ "$(cat "$ST/night" 2>/dev/null)" = "$(date +%Y%m%d)" ] && [ -z "$TPWA_FORCE" ] && return 0; date +%Y%m%d > "$ST/night"
  F=$(( $(date +%s) - 7200 ))
  if hw_dev HWE-WTR >/dev/null && [ -s "$HWR/water5.csv" ]; then V=$(awk -F, -v f=$F '$1>=f{print $3}' "$HWR/water5.csv")
  else V=$(curl -s -m 10 "$TOON/hcb_rrd?action=getRrdData&loggerName=water_flow&rra=5min&readableTime=0&nullForNaN=1&from=$F" | tr ',' '\n' | sed -n 's/.*: *\([0-9.][0-9.]*\).*/\1/p'); fi
  [ -n "$V" ] || return 0
  C=$(echo "$V" | wc -l); Z=$(echo "$V" | awk '$1<=0' | wc -l)
  [ "$C" -ge 12 ] && [ "$Z" -eq 0 ] && cool leak 72000 && send "Toon: mogelijk waterlek" "Er stroomt al twee uur onafgebroken water (tussen 02:00 en 04:00). Lopende kraan, toilet of lek?" "" 4 droplet
}
# zondagavond: verbruik van deze week tegen vorige week (dagwaarden uit hcb_rrd)
weekly() {
  on WEEKLY || return 0; { [ "$(date +%w)" = 0 ] && [ "$(date +%H)" -ge 19 ]; } || [ "$TPWA_FORCE" = weekly ] || return 0
  W=$(date +%Y%U); [ "$(cat "$ST/weekly" 2>/dev/null)" = "$W" ] && return 0
  F=$(( $(date +%s) - 16 * 86400 ))
  hw_conf
  wk() { if [ "$HW_ON" = 1 ]; then   # HomeWizard: dagstanden (00:00 UTC) uit de eigen geschiedenis
      case $1 in gas_quantity) c=6 ;; elec_quantity_nt) c=3 ;; *) c=2 ;; esac
      awk -F, -v c=$c -v f=$F '$1%86400==0 && $1>=f && $c!=""{print $c}' "$HWD/hour.csv" 2>/dev/null
    else curl -s -m 15 "$TOON/hcb_rrd?action=getRrdData&loggerName=$1&rra=10yrdays&readableTime=0&nullForNaN=1&from=$F" | tr ',' '\n' | sed -n 's/.*: *\([0-9.][0-9.]*\).*/\1/p'; fi | tail -n 15 | awk '{v[NR]=$1} END{if(NR<15){print "x x";exit} printf "%.0f %.0f\n", v[15]-v[8], v[8]-v[1]}'; }
  set -- $(wk gas_quantity); G1=$1; G0=$2; set -- $(wk elec_quantity_nt); N1=$1; N0=$2; set -- $(wk elec_quantity_lt); L1=$1; L0=$2
  [ "$G1" = x ] && [ "$N1" = x ] && return 0
  echo "$W" > "$ST/weekly"
  M=$(awk -v g1="$G1" -v g0="$G0" -v e1="$N1" -v e0="$N0" -v l1="$L1" -v l0="$L0" 'function pct(a,b){return b>0?sprintf(" (%+d%% t.o.v. vorige week)",(a-b)*100/b):""}
    BEGIN{s=""; if(g1!="x")s=s sprintf("Gas: %.1f m3%s\n",g1/1000,pct(g1,g0)); if(e1!="x"&&l1!="x")s=s sprintf("Stroom: %.1f kWh%s",(e1+l1)/1000,pct(e1+l1,e0+l0)); print s}')
  send "Toon: weekoverzicht" "$M"
}

# HomeWizard (als aangezet in de app): elke ronde uitlezen en geschiedenis bijhouden voor de grafieken
. "$DIR/hw-common.sh"
# Uurprijzen (dynamisch contract) en slim schakelen: stekkers op zonnestroom of goedkope uren
. "$DIR/slim-common.sh"
# Stooklijn (alleen met OpenTherm) en slim voorverwarmen: zie klimaat-common.sh
. "$DIR/klimaat-common.sh"; KCLIM=$LOG
# Meldingen van de app zelf, wie er thuis is, kosten uitgelegd en ketelwacht, en de vakantiewacht
. "$DIR/push-common.sh"; . "$DIR/thuis-common.sh"; . "$DIR/waak-common.sh"; . "$DIR/vakantie-common.sh"
# Werkkopie in RAM ($HWR), elk half uur en elk uur naar /mnt/data: spaart het flashgeheugen van de Toon.
hwsave() { for f in 5min.csv water5.csv; do [ -s "$HWR/$f" ] && cp "$HWR/$f" "$HWD/$f.t" && mv "$HWD/$f.t" "$HWD/$f"; done; return 0; }
hwtrim() { [ -s "$1" ] && awk -F, -v t="$2" '$1>=t' "$1" > "$1.t" && mv "$1.t" "$1"; return 0; }
hwlog() {
  hw_conf; W=$(hw_dev HWE-WTR); { [ "$HW_ON" = 1 ] && [ -n "$HW_IP" ]; } || [ -n "$W" ] || return 0
  mkdir -p "$HWD" "$HWR"
  for f in 5min.csv water5.csv; do [ ! -f "$HWR/$f" ] && [ -f "$HWD/$f" ] && cp "$HWD/$f" "$HWR/$f"; done
  # watermeter (HWE-WTR): epoch,stand in liter,liter per minuut
  if [ -n "$W" ]; then
    J=$(curl -s -m 5 "http://$W/api/v1/data"); V=$(hw_num "$J" total_liter_m3)
    if [ -n "$V" ]; then t=$(date +%s); L=$(awk -v t=$t -v v="$V" -v l="$(hw_num "$J" active_liter_lpm)" 'BEGIN{printf "%d,%.0f,%s", t, v*1000, (l==""?0:l)}')
      echo "$L" > "$HWR/water"
      # hoogste stroom sinds het vorige punt bewaren zou een lek verbergen: dus de laagste
      m=$(cat "$HWR/wmin" 2>/dev/null); l=${L##*,}; { [ -z "$m" ] || lt "$l" "$m"; } && m=$l; echo "$m" > "$HWR/wmin"
      [ "$(( t / 300 ))" = "$(cat "$HWR/.w5" 2>/dev/null)" ] || { echo "${L%,*},$m" >> "$HWR/water5.csv"; echo $(( t / 300 )) > "$HWR/.w5"; rm -f "$HWR/wmin"; }
      h=$(( t - t % 3600 )); [ "$(tail -n 1 "$HWD/waterhour.csv" 2>/dev/null | cut -d, -f1)" -ge $h ] 2>/dev/null || echo "$h,${L#*,}" >> "$HWD/waterhour.csv"
    fi
  fi
  [ "$HW_ON" = 1 ] && [ -n "$HW_IP" ] || return 0
  L=$(hw_line "$(hw_get /api/v1/data 5)")
  if [ -z "$L" ]; then
    # na 30 minuten zonder antwoord één melding (valt onder 'slimme meter weggevallen')
    [ -f "$HWR/now" ] && [ $(( $(date +%s) - $(cut -d, -f1 "$HWR/now") )) -gt 1800 ] && on METER && cool hwoff 21600 && send "Toon: HomeWizard" "De P1-meter ($HW_IP) antwoordt al een halfuur niet. Stroom en gas worden nu niet bijgehouden."
    return 0
  fi
  echo "$L" > "$HWR/now"; t=${L%%,*}
  [ "$(( t / 300 ))" = "$(cat "$HWR/.5" 2>/dev/null)" ] || { echo "$L" >> "$HWR/5min.csv"; echo $(( t / 300 )) > "$HWR/.5"; }
  # uurstand: laatste regel in het bestand bepaalt of dit uur er al is (ook na een herstart)
  h=$(( t - t % 3600 ))
  [ "$(tail -n 1 "$HWD/hour.csv" 2>/dev/null | cut -d, -f1)" -ge $h ] 2>/dev/null || {
    echo "$h,${L#*,}" >> "$HWD/hour.csv"; hwtrim "$HWR/5min.csv" $(( t - 172800 )); hwtrim "$HWR/water5.csv" $(( t - 172800 )); hwsave; }
  D=$(date +%Y%m%d); [ "$(cut -d' ' -f1 "$HWD/day0" 2>/dev/null)" = "$D" ] || echo "$D $(echo "$L" | cut -d, -f2-6 | tr ',' ' ')" > "$HWD/day0"
  [ "$HW_INJ" = 1 ] && hw_inject "$L"
  return 0
}

n=0; r=0
while :; do
  r=$((r + 1)); loadconf
  # nieuwe versie geïnstalleerd: opnieuw starten met het nieuwe script
  [ "$(cat "$DIR/version.txt" 2>/dev/null)" = "$VER" ] || { rm -f "$PID"; exec sh "$DIR/toon-monitor.sh"; }
  hwlog
  zwave                              # los van de thermostaat: een rookalarm mag nooit wachten
  prijs_tick; slim_tick              # na hwlog en zwave: die lezen de meter en de stekkers
  thuis_tick; [ $((r % 5)) -eq 2 ] && vak_tick   # iedereen weg, en de vakantie: voor het voorverwarmen
  klimaat_tick                       # stooklijn (hooguit elke 15 min) en voorverwarmen (elke minuut)
  [ $((r % 5)) -eq 1 ] && boilerfault
  [ $((r % 3)) -eq 0 ] && watch8099
  J=$(curl -s -m 8 "$TOON/happ_thermstat?action=getThermostatInfo")
  T=$(val currentTemp); S=$(val currentSetpoint); B=$(val burnerInfo); M=$(val currentModulationLevel); ER=$(val errorFound); OT=$(val otCommError)
  if [ -n "$T" ] && [ -n "$S" ]; then
    now=$(date +%s); echo "$now,$T,$S,${B:-0},${M:-0}" >> "$LOG"
    boost
    if [ -n "$ER" ] && chg er "$ER" 255 && on BOILER; then
      if [ "$ER" = "255" ]; then send "Toon" "Ketelfout opgelost"; else send "Toon: ketelfout" "Foutcode $ER. Zie het display van de ketel of de handleiding van de ketel."; fi
    fi
    if [ -n "$OT" ] && chg ot "$OT" 0 && on BOILER; then
      if [ "$OT" = "0" ]; then send "Toon" "Communicatie met de ketelmodule hersteld"; else send "Toon: ketelmodule" "Communicatiefout met de ketelmodule"; fi
    fi
    if on COLD && [ "$T" -lt "$LOW_TEMP" ] && cool low 21600; then send "Toon: koud" "Het is $(fmt "$T") graden"; fi
    if [ "$(wc -l < "$LOG")" -ge 31 ]; then
      old=$(tail -n 31 "$LOG" | head -n 1); OT0=$(echo "$old" | cut -d, -f1); OLDT=$(echo "$old" | cut -d, -f2); OLDS=$(echo "$old" | cut -d, -f3)
      if on DROPN && [ $((now - OT0)) -le 2400 ] && [ $((OLDT - T)) -ge "$DROP" ] && [ "$S" -ge $((OLDS - 50)) ] && cool drop 10800; then
        B0=$(tsbase); AC=""; [ -n "$B0" ] && AC="http, Lager zetten (15°), $B0/happ_thermstat?action=setSetpoint&Setpoint=1500, method=GET, clear=true"
        send "Toon: snelle daling" "Van $(fmt "$OLDT") naar $(fmt "$T") graden in 30 minuten. Raam open?" "$AC"
      fi
    fi
    n=$((n + 1))
    [ $((n % 10)) -eq 1 ] && pressure
    dag_tick; [ $((n % 5)) -eq 4 ] && ketel_tick
    [ $((n % 60)) -eq 1 ] && { sh "$DIR/reinstall.sh" tile 2>/dev/null; daily; weekly; }
    [ $((n % 10)) -eq 3 ] && night     # vaker kijken: een ronde duurt iets langer dan een minuut, dus "elk uur" kon het uur van vier missen
    [ $((n % 30)) -eq 0 ] && cp "$LOG" "$PERS" 2>/dev/null
    [ $((n % 60)) -eq 0 ] && { tail -n 4320 "$LOG" > "$LOG.t" && mv "$LOG.t" "$LOG"; }
    [ $(( (n - 1) % 1440 )) -eq 0 ] && sh "$DIR/backup-config.sh" >/dev/null 2>&1
  fi
  [ "$MAXLOOPS" -gt 0 ] && [ "$r" -ge "$MAXLOOPS" ] && break
  sleep "$SLEEP"
done
