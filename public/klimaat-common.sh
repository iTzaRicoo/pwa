#!/bin/sh
# Gedeeld door toon-monitor.sh, cgi-klimaat.sh, rollback.sh en uninstall.sh (ingelezen met '.').
#
# 1. Stooklijn: de maximale aanvoertemperatuur van de ketel volgt de buitentemperatuur. Dat is dezelfde
#    instelling als 'maximale aanvoertemperatuur' op het Toon-scherm (BoxTalk SetChSettings maxHeaterTemp).
#    De Toon regelt de aanvoer zelf; de app begrenst die alleen: zacht weer = lagere aanvoer = de ketel
#    condenseert beter en pendelt minder. Werkt ALLEEN als de Toon via OpenTherm met de ketel praat
#    (ot_check); anders komt de app niet aan de ketel en zet hij de oorspronkelijke waarde terug.
# 2. Slim voorverwarmen: begint de volgende, warmere programmastand eerder, zodat het op tijd warm is.
#    Hoeveel eerder: geleerd uit het klimaatlog (hoe snel wordt het hier warmer) en bijgesteld met de
#    buitentemperatuur op dat moment (verwachting): kouder dan de afgelopen dagen = eerder beginnen.
#    Het zet alleen de temperatuur van de volgende stand iets eerder; de Toon gaat op het normale
#    tijdstip gewoon verder met zijn programma.
# Instellingen: $DATA/klimaat.conf, alleen getallen (de app controleert ze; nooit als shell ingelezen).
# Alle variabelen hier beginnen met k_ of K: de bewaking gebruikt korte namen (T, S, J, ...) zelf.
KC=$DATA/klimaat.conf; KL=$DATA/klimaat.log; KR=${TPWA_RUN:-/tmp}/tpwa-klimaat
KBXT=${BXT_BIN:-/qmf/bin/bxt}; [ -x "$KBXT" ] || KBXT=/HCBv2/bin/bxt
KTOON=${TOON_URL:-${TOON_LOCAL:-http://127.0.0.1}}
KMETEO=${TPWA_METEO:-https://api.open-meteo.com/v1/forecast}
KCLIM=${TPWA_CLIMATE:-/tmp/toon-climate.log}

# kc SLEUTEL standaard: getal uit klimaat.conf
kc() { k_v=""; [ -f "$KC" ] && while IFS= read -r k_r || [ -n "$k_r" ]; do case "$k_r" in "$1="*) k_w=${k_r#*=}; case "${k_w#-}" in ''|.*|*[!0-9.]*) ;; *) k_v=$k_w; break ;; esac ;; esac; done < "$KC"; echo "${k_v:-$2}"; }
kc_set() { [ -f "$KC" ] || : > "$KC"; grep -v "^$1=" "$KC" > "$KC.t"; echo "$1=$2" >> "$KC.t"; mv "$KC.t" "$KC"; }
klog() { echo "$(date '+%F %T') $*" >> "$KL"; [ "$(wc -l < "$KL")" -gt 300 ] && { tail -n 200 "$KL" > "$KL.t" && mv "$KL.t" "$KL"; }; return 0; }
# leeftijd van een bestand in seconden (groot als het er niet is)
k_age() { if [ -f "$1" ]; then echo $(( $(date +%s) - $(date -r "$1" +%s 2>/dev/null || echo 0) )); else echo 999999; fi; }
# opdracht met tijdslimiet in seconden (de Toon 2 heeft geen 'timeout'). Kijkt elke 0,2 s (usleep staat op
# de Toon 2), zodat een snel antwoord van bxt (meestal ruim onder een seconde) niet een hele seconde kost.
k_to() { k_s=$(( $1 * 5 )); shift; "$@" & k_p=$!; k_i=0
  while kill -0 $k_p 2>/dev/null; do [ $k_i -ge "$k_s" ] && { kill $k_p 2>/dev/null; return 124; }
    if usleep 200000 2>/dev/null; then k_i=$((k_i + 1)); else sleep 1; k_i=$((k_i + 5)); fi; done; wait $k_p; }
# BoxTalk lezen: wacht op het antwoord (-r -w -1, zoals cgi-bxt.sh); één regel. Let op: bxt op de Toon 2
# schrijft het XML-antwoord naar stderr (stdout heeft alleen zijn eigen logregels), dus 2>&1.
k_bxtr() { [ -x "$KBXT" ] || return 1; k_to 8 "$KBXT" -c "$@" -r -w -1 2>&1 | tr '\n' ' '; }
xget() { printf '%s' "$1" | sed -n "s/.*<$2>\([^<]*\)<\/$2>.*/\1/p" | head -n 1; }
k_fmt() { awk -v v="$1" 'BEGIN{printf "%.1f", v/100}' | tr . ,; }

# ---------------------------------------------------------------------------------------------------
# OpenTherm-controle. De stooklijn werkt alleen als ALLE vier kloppen:
#   1. de ketelmodule is verbonden                 (boilerModuleConnected = 1, BoxTalk)
#   2. de Toon ziet een OpenTherm-ketel            (haveOTBoiler = 1; 0 bij een aan/uit-aansluiting)
#   3. geen communicatiefout met de ketel           (otCommError = 0)
#   4. de ketel vult de OpenTherm-tabel echt in     (printTableInfo: minstens één regel met updated > 0)
# Is iets niet te lezen, dan telt dat als 'nee'. Uitslag 5 minuten bewaard ($1 = maximale leeftijd).
ot_check() {
  mkdir -p "$KR"
  if [ "$(k_age "$KR/ot")" -lt "${1:-300}" ]; then read -r OT_OK OT_WHY < "$KR/ot"; [ "$OT_OK" = 1 ]; return; fi
  OT_OK=0
  k_x=$(k_bxtr -d :happ_thermstat -s specific1 -n GetDataSet -a dataSet -v thermostatInfo)
  k_m=$(xget "$k_x" boilerModuleConnected); k_h=$(xget "$k_x" haveOTBoiler)
  k_e=$(curl -s -m 8 "$KTOON/happ_thermstat?action=getThermostatInfo" | sed -n 's/.*"otCommError": *"\{0,1\}\([0-9]*\).*/\1/p')
  k_u=$(curl -s -m 10 "$KTOON/happ_thermstat?action=printTableInfo" | tr '}' '\n' | grep -c "'updated':'[1-9]")
  if [ -z "$k_m" ]; then OT_WHY="De ketelgegevens van de Toon zijn niet te lezen (BoxTalk)"
  elif [ "$k_m" != 1 ]; then OT_WHY="De ketelmodule is niet verbonden"
  elif [ "$k_h" != 1 ]; then OT_WHY="De Toon ziet geen OpenTherm-ketel (de ketel hangt aan de aan/uit-aansluiting)"
  elif [ -z "$k_e" ]; then OT_WHY="De thermostaat van de Toon is niet te lezen"
  elif [ "$k_e" != 0 ]; then OT_WHY="Communicatiefout tussen Toon en ketel (OpenTherm)"
  elif [ "${k_u:-0}" -lt 1 ]; then OT_WHY="De ketel geeft geen OpenTherm-gegevens door"
  else OT_OK=1; OT_WHY="De Toon praat via OpenTherm met de ketel"; fi
  echo "$OT_OK $OT_WHY" > "$KR/ot"; echo "${k_m:-?} ${k_h:-?} ${k_e:-?} ${k_u:-0}" > "$KR/ot.detail"
  [ "$OT_OK" = 1 ]
}

# ---------------------------------------------------------------------------------------------------
# Buitentemperatuur. Open-Meteo voor de ingestelde locatie: elk uur, met de verwachting voor 12 uur.
weer_haal() {   # $1 = nu meteen (anders hooguit één keer per uur, na een fout pas na 10 minuten opnieuw)
  mkdir -p "$KR"; k_la=$(kc LAT ""); k_lo=$(kc LON "")
  [ -n "$k_la" ] && [ -n "$k_lo" ] || return 1
  [ -z "$1" ] && { [ "$(k_age "$KR/weer")" -lt 3300 ] || [ "$(k_age "$KR/weer.poging")" -lt 600 ]; } && return 0
  touch "$KR/weer.poging"
  k_u="$KMETEO?latitude=$k_la&longitude=$k_lo&current=temperature_2m&hourly=temperature_2m&forecast_hours=12&timezone=UTC&timeformat=unixtime"
  k_j=$(curl -fsS -m 20 "$k_u" 2>/dev/null || curl -fsS -m 20 --cacert "$DIR/cacert.pem" "$k_u" 2>/dev/null)
  k_c=$(printf '%s' "$k_j" | sed -n 's/.*"current":{[^}]*"temperature_2m":\(-\{0,1\}[0-9][0-9.]*\).*/\1/p')
  echo "$k_c" | grep -qE '^-?[0-9]{1,2}(\.[0-9]+)?$' || return 1
  echo "$k_c" > "$KR/weer.t" && mv "$KR/weer.t" "$KR/weer"
  printf '%s' "$k_j" | sed -n 's/.*"hourly":{"time":\[\([0-9,]*\)\],"temperature_2m":\[\([-0-9.,a-z]*\)\]}.*/\1|\2/p' |
    awk -F'|' '{n=split($1,t,",");split($2,v,",");for(i=1;i<=n;i++)if(v[i]!="null"&&v[i]!="")print t[i], v[i]}' > "$KR/verwachting"
  # de buitentemperatuur van de afgelopen 3 dagen (voor voorverwarmen: kouder dan gewoonlijk?)
  echo "$(date +%s) $k_c" >> "$KR/buiten.log"; tail -n 72 "$KR/buiten.log" > "$KR/buiten.t" && mv "$KR/buiten.t" "$KR/buiten.log"
  return 0
}
# buiten_temp: "graden bron". Eerst de buitenvoeler van de ketel (OpenTherm id 27, alleen als de ketel
# hem echt doorgeeft), anders Open-Meteo (hooguit 3 uur oud). Niets bekend: lege uitvoer, rc 1.
buiten_temp() {
  k_o=$(curl -s -m 10 "$KTOON/happ_thermstat?action=printTableInfo" | tr '}' '\n' | sed -n "s/.*'dataId':'27' *, *'value0':'\([0-9A-Fa-f][0-9A-Fa-f]\)' *, *'value1':'\([0-9A-Fa-f][0-9A-Fa-f]\)' *, *'updated':'[1-9][0-9]*'.*/\1\2/p" | head -n 1)
  if [ -n "$k_o" ]; then
    k_t=$(( 0x$k_o )); [ $k_t -gt 32767 ] && k_t=$((k_t - 65536))
    if [ $k_t -gt -10240 ] && [ $k_t -lt 12800 ]; then awk -v v=$k_t 'BEGIN{printf "%.1f ketel\n", v/256}'; return 0; fi
  fi
  [ "$(k_age "$KR/weer")" -lt 10800 ] && { echo "$(cat "$KR/weer") weer"; return 0; }
  return 1
}

# ---------------------------------------------------------------------------------------------------
# Stooklijn: rechte lijn door (20 graden buiten, STOOK_VOET) en (-10 graden buiten, STOOK_KOUD),
# daarbuiten vlak, en nooit boven STOOK_MAX (de maximale aanvoer die je zelf instelt). Hele graden.
stook_doel() {
  awk -v b="$1" -v v="$(kc STOOK_VOET 30)" -v k="$(kc STOOK_KOUD 60)" -v m="$(kc STOOK_MAX 60)" 'BEGIN{
    a = v + (k - v) * (20 - b) / 30
    if (a < v) a = v; if (a > k) a = k; if (a > m) a = m
    printf "%d\n", a + 0.5 }'
}
# ketelinstellingen lezen: zet k_ht (soort verwarming), k_mx (maximale aanvoer), k_rt (opwarmsnelheid)
k_ch() {
  k_x=$(k_bxtr -d :happ_thermstat -s Thermostat -n GetChSettings)
  k_ht=$(xget "$k_x" heatingType); k_mx=$(xget "$k_x" maxHeaterTemp); k_rt=$(xget "$k_x" maxHeatingRate | awk '{print $1+0}')
  echo "$k_mx" | grep -qE '^[0-9]+$' && echo "$k_ht" | grep -qE '^[0-9]+$' && echo "$k_rt" | grep -qE '^[0-9.]+$'
}
# alleen maxHeaterTemp veranderen; soort verwarming en opwarmsnelheid blijven zoals ze zijn. Daarna teruglezen.
k_zet() {
  k_to 10 "$KBXT" -d :happ_thermstat -s Thermostat -n SetChSettings -a heatingType -v "$k_ht" -a maxHeaterTemp -v "$1" -a maxHeatingRate -v "$k_rt" >/dev/null 2>&1
  sleep 1; k_ch && [ "$k_mx" = "$1" ]
}
stook_status() { mkdir -p "$KR"; echo "$1|$2|${3:-}|${4:-}|${5:-}|$(date +%s)" > "$KR/stook.status"; }
# de waarde van voor de stooklijn terugzetten (bij uitzetten, geen OpenTherm meer, terugzetten of verwijderen)
stook_herstel() {
  [ -f "$DATA/stook.orig" ] || return 0
  k_or=$(cat "$DATA/stook.orig"); echo "$k_or" | grep -qE '^[0-9]+$' || { rm -f "$DATA/stook.orig"; return 0; }
  k_ch || { klog "stooklijn: terugzetten op $k_or graden lukt nu niet (ketelinstellingen niet te lezen), later opnieuw"; return 1; }
  if [ "$k_mx" != "$k_or" ] && ! k_zet "$k_or"; then klog "stooklijn: terugzetten op $k_or graden mislukt (Toon geeft ${k_mx:-niets}), later opnieuw"; return 1; fi
  rm -f "$DATA/stook.orig"; klog "stooklijn: maximale aanvoer teruggezet op $k_or graden ($1)"; return 0
}
stook_tick() {   # elke ronde van de bewaking; doet hooguit elke 15 minuten iets ($1 = nu meteen)
  mkdir -p "$KR"
  if [ "$(kc STOOK_AAN 0)" != 1 ]; then
    [ -f "$DATA/stook.orig" ] && stook_herstel "stooklijn uitgezet"
    stook_status uit "De stooklijn staat uit"; return 0
  fi
  [ -z "$1" ] && [ "$(k_age "$KR/stook.t")" -lt 900 ] && return 0
  touch "$KR/stook.t"
  if ! ot_check "$([ -n "$1" ] && echo 0 || echo 300)"; then
    [ -f "$DATA/stook.orig" ] && stook_herstel "geen OpenTherm: $OT_WHY"
    stook_status gepauzeerd "$OT_WHY"; return 0
  fi
  k_ch || { stook_status fout "De ketelinstellingen zijn niet te lezen"; return 0; }
  # de oorspronkelijke waarde één keer bewaren, in /mnt/data (blijft bij een herstart)
  [ -f "$DATA/stook.orig" ] || { echo "$k_mx" > "$DATA/stook.orig"; klog "stooklijn aan; oorspronkelijke maximale aanvoer $k_mx graden bewaard"; }
  k_mm=$(kc STOOK_MAX 60); k_bt=$(buiten_temp); k_b=${k_bt% *}; k_bron=${k_bt#* }
  if [ -z "$k_bt" ]; then
    k_d=$k_mm; k_r="geen buitentemperatuur ($([ -n "$(kc LAT "")" ] && echo "weer niet te halen" || echo "locatie niet ingesteld")): de ingestelde maximale aanvoer"; k_b=""
  else k_d=$(stook_doel "$k_b"); k_r="buiten $k_b graden ($([ "$k_bron" = ketel ] && echo "buitenvoeler van de ketel" || echo "Open-Meteo"))"; fi
  k_df=$((k_d - k_mx)); [ $k_df -lt 0 ] && k_df=$((-k_df))
  # pas bij 2 graden verschil schrijven (minder schrijfacties op de Toon); boven het maximum altijd
  if [ $k_df -ge 2 ] || [ "$k_mx" -gt "$k_mm" ]; then
    k_oud=$k_mx
    if k_zet "$k_d"; then klog "stooklijn: maximale aanvoer $k_oud -> $k_d graden ($k_r)"
    else klog "stooklijn: instellen op $k_d graden mislukt (Toon geeft ${k_mx:-niets})"; stook_status fout "Instellen op $k_d graden mislukt" "$k_b" "$k_d" "$k_mx"; return 0; fi
  fi
  stook_status actief "$k_r" "$k_b" "$k_d" "$k_mx"
}

# ---------------------------------------------------------------------------------------------------
# Slim voorverwarmen
# vv_rate: "snelheid bron aantal": hoeveel honderdsten graad per uur het hier warmer wordt als de ketel
# moet stoken. Uit het klimaatlog (regels tijd,temp,setpoint,brander,modulatie), twee soorten metingen:
#  a. vensters van 30 minuten waarin het setpoint gelijk bleef, minstens 0,5 graad boven de temperatuur
#     lag en nog niet gehaald werd;
#  b. periodes van 30 minuten tot 4 uur waarin de ketel stookte (brander 1) of de Toon zelf voorverwarmde
#     (brander 3). Op een Toon die zelf voorverwarmt is dat vaak de enige bruikbare meting.
# Mediaan van minstens 2 metingen (bij een even aantal de lagere: liever iets te vroeg dan te laat);
# anders 100 (1 graad per uur). Elk uur opnieuw.
vv_rate() {
  mkdir -p "$KR"
  [ "$(k_age "$KR/vv.rate")" -lt 3600 ] && { cat "$KR/vv.rate"; return 0; }
  k_l=$(awk -F, 'NF>=3 && $1>0 { t[n]=$1; T[n]=$2; S[n]=$3; B[n]=$4; n++ }
    END {
      s = -1
      for (i = 0; i <= n; i++) {
        on = (i < n && (B[i] == 1 || B[i] == 3))
        if (on && s < 0) s = i
        else if (!on && s >= 0) {
          e = i - 1; d = t[e] - t[s]
          # 30 min tot 4 uur, en zonder grote gaten in het log (minstens 80% van de minuten aanwezig)
          if (d >= 1800 && d <= 14400 && (e - s + 1) * 60 >= 0.8 * d) { r = (T[e] - T[s]) * 3600 / d; if (r > 0) print int(r) }
          s = -1
        }
      }
      j = 0
      for (i = 0; i < n; i++) {
        if (S[i] - T[i] < 50) continue
        if (j < i) j = i
        while (j < n && t[j] < t[i] + 1800) j++
        if (j >= n) break
        if (t[j] - t[i] > 2100) continue
        ok = 1; for (k = i; k <= j; k++) if (S[k] != S[i] || T[k] >= S[i]) { ok = 0; break }
        if (!ok) continue
        d = (T[j] - T[i]) * 3600 / (t[j] - t[i]); if (d > 0) print int(d)
        i = j
      } }' "$KCLIM" 2>/dev/null | sort -n | awk '{v[NR]=$1} END{ if (NR >= 2) print v[int((NR + 1) / 2)], NR; else print "", NR }')
  k_rv=${k_l% *}; k_n=${k_l##* }
  if echo "$k_rv" | grep -qE '^[0-9]+$' && [ "$k_rv" -ge 20 ] && [ "$k_rv" -le 1000 ]; then echo "$k_rv geleerd ${k_n:-0}" > "$KR/vv.rate"
  else echo "100 standaard ${k_n:-0}" > "$KR/vv.rate"; fi
  cat "$KR/vv.rate"
}
# verwachte buitentemperatuur om tijdstip $1 (uur ervoor), anders die van nu, anders leeg
vv_buiten_om() {
  k_v=$(awk -v t="$1" '$1 <= t { v = $2 } END { if (v != "") print v }' "$KR/verwachting" 2>/dev/null)
  [ -n "$k_v" ] || { k_bt=$(buiten_temp) && k_v=${k_bt% *}; }
  echo "$k_v"
}
# factor x100: 3% langer per graad dat het straks kouder is dan gemiddeld de afgelopen dagen (0,7 tot 1,6)
vv_factor() {
  k_g=$(awk '{ s += $2; n++ } END { if (n >= 6) printf "%.1f", s / n }' "$KR/buiten.log" 2>/dev/null)
  [ -n "$1" ] && [ -n "$k_g" ] || { echo 100; return 0; }
  awk -v b="$1" -v g="$k_g" 'BEGIN{ f = 1 + 0.03 * (g - b); if (f < 0.7) f = 0.7; if (f > 1.6) f = 1.6; printf "%d\n", f * 100 + 0.5 }'
}
vv_status() { mkdir -p "$KR"; echo "$1|$2|${3:-}|${4:-}|${5:-}|${6:-}|$(date +%s)" > "$KR/vv.status"; }
vv_tick() {   # elke ronde van de bewaking (elke minuut): het moment van starten moet kloppen
  [ "$(kc VV_AAN 0)" = 1 ] || { vv_status uit "Slim voorverwarmen staat uit"; return 0; }
  mkdir -p "$KR"
  k_j=$(curl -s -m 8 "$KTOON/happ_thermstat?action=getThermostatInfo")
  k_T=$(printf '%s' "$k_j" | sed -n 's/.*"currentTemp": *"\{0,1\}\(-\{0,1\}[0-9]*\).*/\1/p'); k_S=$(printf '%s' "$k_j" | sed -n 's/.*"currentSetpoint": *"\{0,1\}\([0-9]*\).*/\1/p')
  k_P=$(printf '%s' "$k_j" | sed -n 's/.*"programState": *"\{0,1\}\([0-9]*\).*/\1/p'); k_NT=$(printf '%s' "$k_j" | sed -n 's/.*"nextTime": *"\{0,1\}\([0-9]*\).*/\1/p')
  k_NS=$(printf '%s' "$k_j" | sed -n 's/.*"nextSetpoint": *"\{0,1\}\([0-9]*\).*/\1/p')
  [ -n "$k_T" ] && [ -n "$k_S" ] && [ -n "$k_NT" ] && [ -n "$k_NS" ] || { vv_status wacht "De thermostaat is niet te lezen"; return 0; }
  k_now=$(date +%s)
  # al eerder begonnen voor deze stand: de Toon staat nu 'tijdelijk' tot die tijd, niets meer doen
  [ "$(cat "$KR/vv.gedaan" 2>/dev/null)" = "$k_NT" ] && [ "$k_NT" -gt "$k_now" ] && return 0
  [ "$k_P" = 1 ] || { vv_status wacht "Het programma staat niet aan (handmatig, vakantie of tijdelijk)"; return 0; }
  [ -f "$DATA/boost" ] && { vv_status wacht "Er loopt een Boost"; return 0; }
  [ "$k_NT" -gt "$k_now" ] || { vv_status wacht "Geen volgende programmastand bekend"; return 0; }
  { [ "$k_NS" -gt "$k_S" ] && [ "$k_NS" -gt $((k_T + 20)) ]; } || { vv_status wacht "De volgende stand ($(date -d @"$k_NT" +%H:%M)) is niet warmer"; return 0; }
  k_rl=$(vv_rate); k_rate=${k_rl%% *}; k_bs=$(vv_buiten_om "$k_NT"); k_f=$(vv_factor "$k_bs"); k_vm=$(kc VV_MAX 120)
  k_ld=$(( (k_NS - k_T) * 60 * k_f / (k_rate * 100) ))
  [ $k_ld -gt "$k_vm" ] && k_ld=$k_vm; [ $k_ld -lt 0 ] && k_ld=0
  k_st=$((k_NT - k_ld * 60))
  if [ "$k_now" -ge $k_st ]; then
    if curl -s -m 8 "$KTOON/happ_thermstat?action=setSetpoint&Setpoint=$k_NS" | grep -q '"result" *: *"ok"'; then
      echo "$k_NT" > "$KR/vv.gedaan"
      klog "voorverwarmen: $(k_fmt "$k_NS") graden om $(date +%H:%M) in plaats van $(date -d @"$k_NT" +%H:%M) ($(( (k_NT - k_now) / 60 )) min eerder; binnen $(k_fmt "$k_T"), opwarmen $(k_fmt "$k_rate") graden/uur, buiten straks ${k_bs:-onbekend})"
      vv_status bezig "Opwarmen naar $(k_fmt "$k_NS") graden voor $(date -d @"$k_NT" +%H:%M)" "$k_st" "$k_NT" "$k_NS" "$k_ld"
    else vv_status fout "De Toon nam de temperatuur niet aan"; fi
  else
    vv_status gepland "Begint om $(date -d @$k_st +%H:%M) met opwarmen naar $(k_fmt "$k_NS") graden voor $(date -d @"$k_NT" +%H:%M)" "$k_st" "$k_NT" "$k_NS" "$k_ld"
  fi
}

# alles in één ronde van de bewaking
klimaat_tick() { weer_haal; stook_tick; vv_tick; return 0; }
# alles uit en de ketel terug zoals hij was (terugzetten naar een oudere versie, verwijderen)
klimaat_uit() {
  [ -f "$KC" ] && { kc_set STOOK_AAN 0; kc_set VV_AAN 0; }
  stook_herstel "$1"; return 0
}
