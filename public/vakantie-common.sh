# Gedeeld door toon-monitor.sh en cgi-vakantie.sh: twee dingen bij de vakantiestand van de Toon zelf.
#  1. Warm terug: de Toon begint pas op het moment dat je terug bent weer te stoken. In een koud huis is het dan uren te laat.
#     Met WARM=1 begint hij eerder: zoveel als nodig is volgens de geleerde opwarmsnelheid en het weer (hooguit een etmaal).
#  2. Vakantiewacht: zolang je weg bent let de Toon extra op. Er hoort geen water te lopen, het mag niet kouder worden dan je
#     instelde, en elke ochtend komt er een kort bericht dat alles goed is. Blijft dat bericht weg, dan weet je ook iets.
#   $DATA/vakantie.conf   WARM=0|1  WACHT=0|1       $DATA/vakantie.terug   eindtijd, zolang we voor je terugkomst aan het opwarmen zijn
VKC=$DATA/vakantie.conf; VKT=$DATA/vakantie.terug; VKR=${TPWA_RUN:-/tmp}/tpwa-vak; VKU=${TOON_URL:-${TOON_LOCAL:-http://127.0.0.1}}
vc() { v_v=$(sed -n "s/^$1=\([01]\)\$/\1/p" "$VKC" 2>/dev/null | head -n 1); echo "${v_v:-$2}"; }
v_api() { curl -s -m 10 "$VKU/happ_thermstat?action=$1"; }
v_ok() { v_api "$1" | grep -q '"result" *: *"ok"'; }
# de vakantie die nu loopt: v_id, v_b (begin), v_e (einde); 1 = geen
v_nu() {
  v_l=$(v_api GetHolidays | tr -d ' \n' | sed 's/},{/}\n{/g' | awk -v n="$(date +%s)" 'function f(k){return match($0,"\"" k "\":\"?[^\",}]+")?substr($0,RSTART+length(k)+3,RLENGTH-length(k)-3):""} {b=f("startTimeT");e=f("endTimeT");i=f("entryId");gsub(/"/,"",b);gsub(/"/,"",e);gsub(/"/,"",i);if(b+0>0&&b+0<=n&&e+0>n){print i,b+0,e+0;exit}}')
  [ -n "$v_l" ] || return 1; read -r v_id v_b v_e <<I
$v_l
I
  echo "$v_id" | grep -qE '^[A-Za-z0-9_-]{1,40}$'
}
# temperatuur van de stand Thuis (honderdsten); onbekend: 20 graden
v_thuis() { v_h=$(curl -s -m 10 "$VKU/hcb_config?action=getObjectConfigTree&package=happ_thermstat&internalAddress=thermostatStates" | tr -d ' \n' | sed 's/},{/}\n{/g' | sed -n 's/.*"id":\["1"\].*"tempValue":\["\([0-9]*\)"\].*/\1/p' | head -n 1); { [ -n "$v_h" ] && [ "$v_h" -ge 1000 ] && [ "$v_h" -le 3000 ]; } 2>/dev/null && echo "$v_h" || echo 2000; }
v_kamer() { v_api getThermostatInfo | sed -n "s/.*\"$1\": *\"\{0,1\}\(-\{0,1\}[0-9]*\).*/\1/p"; }
# hoeveel minuten voor terugkomst beginnen
v_vooraf() { v_r=$(vv_rate); v_f=$(vv_factor "$(vv_buiten_om "$1")"); v_m=$(( ($(v_thuis) - $2) * 60 * v_f / (${v_r%% *} * 100) + 30 )); [ $v_m -lt 0 ] && v_m=0; [ $v_m -gt 1440 ] && v_m=1440; echo $v_m; }
# loopt er water terwijl niemand thuis is? 0 = ja, al tien minuten of langer
v_water() {
  if hw_dev HWE-WTR >/dev/null && [ -s "$HWR/water5.csv" ]; then tail -n 3 "$HWR/water5.csv" | awk -F, -v n="$(date +%s)" '$1>=n-1200{k++;if($3>0)w++} END{exit !(k>=2&&w==k)}'; return; fi
  curl -s -m 10 "$VKU/hcb_rrd?action=getRrdData&loggerName=water_flow&rra=5min&readableTime=0&nullForNaN=1&from=$(( $(date +%s) - 1200 ))" | tr ',' '\n' | sed -n 's/.*: *\([0-9.][0-9.]*\).*/\1/p' | tail -n 3 | awk '{k++;if($1>0)w++} END{exit !(k>=2&&w==k)}'
}
vak_tick() {   # elke vijf minuten
  mkdir -p "$VKR"; kloktijd || return 0; v_n=$(date +%s)
  # bezig met opwarmen voor je terugkomst: op de afgesproken tijd neemt het programma het over
  if [ -f "$VKT" ]; then v_te=$(cat "$VKT"); echo "$v_te" | grep -qE '^[0-9]+$' || v_te=0
    if [ "$v_n" -ge "$v_te" ]; then
      if [ "$(v_kamer programState)" != 8 ] || v_ok "changeSchemeState&state=1&temperatureState=1"; then rm -f "$VKT"; klog "vakantie: je bent terug, het programma loopt weer"; fi
      return 0; fi
    # de vakantie moet weg zijn en de stand Thuis vast; lukte een van beide niet, dan nu weer
    if v_nu; then v_ok "RemoveHoliday&entryId=$v_id" || return 0; fi
    [ "$(v_kamer programState)" = 8 ] || [ -f "$VKR/gezet" ] || { v_ok "changeSchemeState&state=8&temperatureState=1" && echo 1 > "$VKR/gezet"; }; return 0; fi
  rm -f "${VKR:?}/gezet"
  [ "$(vc WARM 0)" = 1 ] || [ "$(vc WACHT 0)" = 1 ] || return 0
  v_nu || { rm -f "${VKR:?}/ochtend"; return 0; }
  v_T=$(v_kamer currentTemp); v_S=$(v_kamer currentSetpoint); [ -n "$v_T" ] || return 0
  if [ "$(vc WARM 0)" = 1 ]; then v_min=$(v_vooraf "$v_e" "$v_T")
    if [ "$v_n" -ge $((v_e - v_min * 60)) ]; then
      # eerst opschrijven: valt de stroom uit, dan gaat hij daarna gewoon verder
      echo "$v_e" > "$VKT"; klog "vakantie: $(k_fmt "$v_T") graden binnen, $((v_min / 60)) uur en $((v_min % 60)) minuten voor je terugkomst beginnen met stoken"
      v_ok "RemoveHoliday&entryId=$v_id" && v_ok "changeSchemeState&state=8&temperatureState=1" && echo 1 > "$VKR/gezet"
      on VAK && send "Welkom thuis, straks" "De verwarming is aangegaan, zodat het warm is om $(date -d "@$v_e" +%H:%M)." "" 2 palm_tree vakantie; return 0; fi
  fi
  [ "$(vc WACHT 0)" = 1 ] && on VAK || return 0
  # het eerste uur niet: dan ben je misschien nog aan het vertrekken
  [ $((v_n - v_b)) -ge 3600 ] || return 0
  v_water && cool vakwater 21600 && send "Er loopt water" "Je bent op vakantie, maar er stroomt al minstens tien minuten water in huis. Kan iemand gaan kijken?" "" 5 "droplet,warning" vakantie
  [ -n "$v_S" ] && [ "$v_T" -le $((v_S - 150)) ] && [ "$v_T" -lt 1200 ] && cool vakkou 21600 && send "Het wordt koud in huis" "Het is $(k_fmt "$v_T") graden, terwijl je vakantiestand op $(k_fmt "$v_S") staat. De verwarming doet het misschien niet." "" 4 "snowflake,warning" vakantie
  v_d=$(date +%Y%m%d); if [ "$(date +%H)" -ge 9 ] && [ "$(cat "$VKR/ochtend" 2>/dev/null)" != "$v_d" ] && [ $((v_n - v_b)) -ge 43200 ]; then echo "$v_d" > "$VKR/ochtend"
    v_p=$(cat "${TPWA_RUN:-/tmp}/tpwa-waak/druk" 2>/dev/null); send "Alles goed thuis" "Het is $(k_fmt "$v_T") graden binnen$([ -n "$v_p" ] && echo ", de CV-druk is $(echo "$v_p" | tr . ,) bar"). Fijne vakantie." "" 2 palm_tree vakantie; fi
  return 0
}
