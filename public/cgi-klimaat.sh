#!/bin/sh
# cgi-bin/klimaat: stooklijn (weersafhankelijke maximale aanvoertemperatuur) en slim voorverwarmen.
# Altijd met tok=<token> (zie cgi-common.sh). De bewaking (toon-monitor.sh) voert het uit; dit zet het in.
#   op=get[&snel=1]        instellingen en toestand (OpenTherm, buitentemperatuur, stooklijn, voorverwarmen)
#   op=set&...             instellingen: lat, lon, stook (0/1), max, voet, koud, vv (0/1), vvmax
#                          De stooklijn gaat alleen aan als de Toon via OpenTherm met de ketel praat.
#   op=ot                  OpenTherm opnieuw controleren (zonder de bewaarde uitslag)
DIR=__DIR__
. "$DIR/cgi-common.sh"
. "$DIR/klimaat-common.sh"
json_hdr
check_access; recht klimaat "$(arg op)"

# getal of null; tekst als JSON-tekst
jn() { case "${1#-}" in ''|.*|*.|*[!0-9.]*|*.*.*) echo null ;; *) echo "$1" ;; esac; }
js() { case "$1" in *[!A-Za-z0-9\ .,:\;\(\)%/_-]*) printf '"%s"' "$(printf '%s' "$1" | json)" ;; *) printf '"%s"' "$1" ;; esac; }
veld() { v_s=$1; v_n=$2; case "$v_s" in *"|"*) ;; *) echo "$v_s"; return ;; esac; while [ "$v_n" -gt 1 ]; do case "$v_s" in *"|"*) v_s=${v_s#*|} ;; *) v_s="" ;; esac; v_n=$((v_n - 1)); done; echo "${v_s%%|*}"; }

uit() {
  # snel=1: eerst de vorige uitslag van de ketelcontrole (die duurt op een Toon 1 een paar seconden); de app vraagt daarna zelf de verse
  OTV=true; if [ "$(arg snel)" = 1 ] && [ "$(k_age "$KR/ot")" -ge 300 ]; then OTV=false; OT_OK=0; OT_WHY="Even controleren…"; read -r OT_OK OT_WHY < "$KR/ot" 2>/dev/null; else ot_check >/dev/null 2>&1; fi; read -r OM OH OE OU < "$KR/ot.detail" 2>/dev/null
  BT=$(buiten_temp); B=${BT% *}; BR=${BT#* }
  SS=$(cat "$KR/stook.status" 2>/dev/null); VS=$(cat "$KR/vv.status" 2>/dev/null)
  set -- $(vv_rate 2>/dev/null)
  printf '{"ok":true,"lat":%s,"lon":%s' "$(jn "$(kc LAT "")")" "$(jn "$(kc LON "")")"
  printf ',"stook":%s,"max":%s,"voet":%s,"koud":%s' "$(kc STOOK_AAN 0)" "$(kc STOOK_MAX 60)" "$(kc STOOK_VOET 30)" "$(kc STOOK_KOUD 60)"
  printf ',"vv":%s,"vvmax":%s' "$(kc VV_AAN 0)" "$(kc VV_MAX 120)"
  printf ',"ot":{"vers":%s,"ok":%s,"reden":%s,"module":%s,"otketel":%s,"fout":%s,"tabel":%s}' "$OTV" "$([ "$OT_OK" = 1 ] && echo true || echo false)" "$(js "$OT_WHY")" "$(jn "$OM")" "$(jn "$OH")" "$(jn "$OE")" "$(jn "$OU")"
  printf ',"buiten":%s,"bron":%s' "$(jn "$B")" "$(js "$([ -n "$BT" ] && echo "$BR")")"
  printf ',"verwachting":[%s]' "$(awk '{printf "%s[%s,%s]", (n++?",":""), $1, $2}' "$KR/verwachting" 2>/dev/null)"
  printf ',"orig":%s' "$(jn "$(cat "$DATA/stook.orig" 2>/dev/null)")"
  printf ',"stookstatus":{"staat":%s,"tekst":%s,"buiten":%s,"doel":%s,"nu":%s,"tijd":%s}' "$(js "$(veld "$SS" 1)")" "$(js "$(veld "$SS" 2)")" "$(jn "$(veld "$SS" 3)")" "$(jn "$(veld "$SS" 4)")" "$(jn "$(veld "$SS" 5)")" "$(jn "$(veld "$SS" 6)")"
  printf ',"vvstatus":{"staat":%s,"tekst":%s,"start":%s,"om":%s,"doel":%s,"minuten":%s,"tijd":%s}' "$(js "$(veld "$VS" 1)")" "$(js "$(veld "$VS" 2)")" "$(jn "$(veld "$VS" 3)")" "$(jn "$(veld "$VS" 4)")" "$(jn "$(veld "$VS" 5)")" "$(jn "$(veld "$VS" 6)")" "$(jn "$(veld "$VS" 7)")"
  printf ',"snelheid":%s,"snelheidbron":%s,"vensters":%s' "$(jn "$1")" "$(js "$2")" "$(jn "$3")"
  printf ',"log":%s}\n' "$(js "$(tail -n 25 "$KL" 2>/dev/null)")"
}

case "$(arg op)" in
  get) uit ;;
  ot) rm -f "$KR/ot"; uit ;;
  set)
    LA=$(dec "$(arg lat)"); LO=$(dec "$(arg lon)")
    if [ -n "$LA$LO" ]; then
      echo "$LA" | grep -qE '^-?[0-9]{1,2}(\.[0-9]{1,6})?$' && awk -v v="$LA" 'BEGIN{exit !(v>=-90&&v<=90)}' || fail "Breedtegraad ongeldig"
      echo "$LO" | grep -qE '^-?[0-9]{1,3}(\.[0-9]{1,6})?$' && awk -v v="$LO" 'BEGIN{exit !(v>=-180&&v<=180)}' || fail "Lengtegraad ongeldig"
      # op twee decimalen (ongeveer 1 km): genoeg voor het weer, en niet het precieze adres
      LA=$(awk -v v="$LA" 'BEGIN{printf "%.2f", v}'); LO=$(awk -v v="$LO" 'BEGIN{printf "%.2f", v}')
    fi
    ST=$(arg stook); MX=$(arg max); VT=$(arg voet); KD=$(arg koud); VV=$(arg vv); VM=$(arg vvmax)
    ST=${ST:-$(kc STOOK_AAN 0)}; MX=${MX:-$(kc STOOK_MAX 60)}; VT=${VT:-$(kc STOOK_VOET 30)}; KD=${KD:-$(kc STOOK_KOUD 60)}
    VV=${VV:-$(kc VV_AAN 0)}; VM=${VM:-$(kc VV_MAX 120)}
    { [ "$ST" = 0 ] || [ "$ST" = 1 ]; } || fail "stook moet 0 of 1 zijn"
    { [ "$VV" = 0 ] || [ "$VV" = 1 ]; } || fail "vv moet 0 of 1 zijn"
    int "$MX" 30 90 || fail "Maximale aanvoer moet tussen 30 en 90 graden liggen"
    int "$VT" 20 50 || fail "Aanvoer bij 20 graden buiten moet tussen 20 en 50 graden liggen"
    int "$KD" 30 90 || fail "Aanvoer bij -10 graden buiten moet tussen 30 en 90 graden liggen"
    [ "$VT" -le "$KD" ] || fail "De aanvoer bij -10 graden moet minstens zo hoog zijn als bij 20 graden"
    [ "$VT" -le "$MX" ] || fail "De maximale aanvoer moet minstens zo hoog zijn als de aanvoer bij 20 graden"
    int "$VM" 15 240 || fail "Maximaal eerder beginnen: 15 tot 240 minuten"
    # de stooklijn alleen aanzetten als de Toon nu echt via OpenTherm met de ketel praat
    if [ "$ST" = 1 ] && [ "$(kc STOOK_AAN 0)" != 1 ]; then
      ot_check 0 || fail "De stooklijn kan alleen aan als de Toon via OpenTherm met de ketel praat. Nu: $OT_WHY."
    fi
    [ -n "$LA" ] && { kc_set LAT "$LA"; kc_set LON "$LO"; rm -f "$KR/weer" "$KR/weer.poging" "$KR/verwachting"; }
    kc_set STOOK_AAN "$ST"; kc_set STOOK_MAX "$MX"; kc_set STOOK_VOET "$VT"; kc_set STOOK_KOUD "$KD"; kc_set VV_AAN "$VV"; kc_set VV_MAX "$VM"
    chmod 600 "$KC" 2>/dev/null
    # meteen toepassen, zodat de app de uitkomst laat zien (anders binnen 15 minuten door de bewaking)
    weer_haal nu >/dev/null 2>&1
    stook_tick nu >/dev/null 2>&1
    rm -f "$KR/vv.rate"; vv_tick >/dev/null 2>&1
    uit ;;
  *) fail "op niet toegestaan" ;;
esac
