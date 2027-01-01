#!/bin/sh
# cgi-bin/hw: HomeWizard P1-meter in plaats van de meetadapter van de Toon (altijd met tok=<token>).
#   op=get                      instellingen en of de meter bereikbaar is
#   op=set&on=1&ip=192.168.1.50 aan/uit en adres (bij aan: eerst testen)
#   op=scan                     HomeWizard-apparaten in het thuisnetwerk zoeken (via http://<ip>/api)
#   op=import                   geschiedenis van de Toon overnemen (hcb_rrd: alle dagen, laatste 35 dagen per uur)
#   op=inject&on=1              P1-standen ook aan de Toon zelf doorgeven (Toon 2; zie hw-common.sh)
#   op=devs                     sockets en watermeter met hun stand
#   op=dev_add&ip=..&name=..  op=dev_del&ip=..  op=switch&ip=..&on=0|1
#   op=usage                    zoals happ_pwrusage GetCurrentUsage, maar met HomeWizard-gegevens
#   op=rrd&loggerName=..&rra=..&from=..   zoals hcb_rrd getRrdData, uit de eigen geschiedenis
# De Toon haalt de gegevens op, dus het werkt ook buitenshuis (via Tailscale) en zonder CORS.
DIR=__DIR__
. "$DIR/cgi-common.sh"
. "$DIR/hw-common.sh"
json_hdr
check_access; recht hw "$(arg op)"
hw_conf

TOON=${TOON_LOCAL:-http://127.0.0.1}
fresh() { [ -f "$1" ] && [ $(( $(date +%s) - $(cut -d, -f1 "$1") )) -lt "$2" ]; }
live() { # actuele regel, hooguit 8 seconden oud (meerdere telefoons en grafieken belasten de meter zo niet);
         # bij een storing de laatste van de monitor (hooguit 5 minuten oud)
  fresh "$HWR/now" 8 && { cat "$HWR/now"; return 0; }
  J=$(hw_get /api/v1/data 4) && L=$(hw_line "$J") && [ -n "$L" ] && { mkdir -p "$HWR"; echo "$L" > "$HWR/now.$$" && mv "$HWR/now.$$" "$HWR/now"; echo "$L"; return 0; }
  fresh "$HWR/now" 300 && { cat "$HWR/now"; return 0; }
  return 1
}
okip() { echo "$1" | grep -qE '^[A-Za-z0-9][A-Za-z0-9.-]{0,62}(:[0-9]{1,5})?$'; }
wrconf() { printf '# Ingesteld via de app (%s)\nHW_ON=%s\nHW_IP="%s"\nHW_INJ=%s\n' "$(date '+%F %T')" "$1" "$2" "$3" > "$HWC.t" && mv "$HWC.t" "$HWC"; }

case "$(arg op)" in
  get)
    NXT=false; toon_ctl nxt >/dev/null && NXT=true; WTR=false; hw_dev HWE-WTR >/dev/null && WTR=true
    printf '{"ok":true,"on":%s,"ip":"%s","inject":%s,"nxt":%s,"water":%s,"first":%s,"history":%s}\n' "$([ "$HW_ON" = 1 ] && echo true || echo false)" "$HW_IP" \
      "$([ "$HW_INJ" = 1 ] && echo true || echo false)" $NXT $WTR "$(H=$(head -n 1 "$HWD/hour.csv" 2>/dev/null | cut -d, -f1); echo "${H:-0}")" \
      "$([ -f "$HWD/hour.csv" ] && wc -l < "$HWD/hour.csv" | tr -d ' ' || echo 0)" ;;
  set)
    ON=$(arg on); IP=$(dec "$(arg ip)")
    [ "$ON" = 0 ] || [ "$ON" = 1 ] || fail "on moet 0 of 1 zijn"
    [ -z "$IP" ] || okip "$IP" || fail "Ongeldig adres"
    if [ "$ON" = 1 ]; then
      [ -n "$IP" ] || fail "Vul het adres van de P1-meter in of tik op Zoeken"
      HW_IP=$IP; A=$(hw_get /api 4)
      [ -n "$A" ] || fail "Geen antwoord van $IP. Klopt het adres en staat de P1-meter aan?"
      echo "$A" | grep -q '"product_type" *: *"HWE-P1"' || fail "$IP is geen HomeWizard P1-meter"
      D=$(hw_get /api/v1/data 4)
      echo "$D" | grep -q total_power_import || fail "De lokale API staat uit. Zet hem aan in de HomeWizard Energy-app: Instellingen > Meters > P1-meter > Lokale API."
    fi
    [ "$ON" = 0 ] && [ "$HW_INJ" = 1 ] && { hw_inject_stop; HW_INJ=0; }
    wrconf "$ON" "$IP" "${HW_INJ:-0}"; rm -f "$HWR/now"; mkdir -p "$HWD"; mon_start
    printf '{"ok":true,"on":%s,"ip":"%s"}\n' "$([ "$ON" = 1 ] && echo true || echo false)" "$IP" ;;
  scan)
    ME=$(ip -4 addr show 2>/dev/null | sed -n 's/.*inet \([0-9.]*\)\/.*/\1/p' | grep -v '^127\.' | head -n 1)
    [ -n "$ME" ] || ME=$(ifconfig 2>/dev/null | sed -n 's/.*inet addr:\([0-9.]*\).*/\1/p' | grep -v '^127\.' | head -n 1)
    [ -n "$ME" ] || fail "Eigen netwerkadres onbekend"
    NET=${ME%.*}; O=${TPWA_RUN:-/tmp}/tpwa-hwscan.$$; rm -rf "$O"; mkdir -p "$O"
    i=1
    while [ $i -le 254 ]; do   # in groepjes van 32, zodat de Toon niet vastloopt
      j=$i; while [ $j -lt $((i + 32)) ] && [ $j -le 254 ]; do
        ( R=$(curl -s -m 2 "http://$NET.$j/api" 2>/dev/null); echo "$R" | grep -q '"product_type" *: *"HWE-' && echo "$R" > "$O/$NET.$j" ) &
        j=$((j + 1)); done
      wait; i=$((i + 32))
    done
    lst() { F=1; for f in "$O"/*; do [ -f "$f" ] || continue; TY=$(sed -n 's/.*"product_type" *: *"\([A-Z0-9-]*\)".*/\1/p' "$f"); case "$1:$TY" in p1:HWE-P1|dev:HWE-SKT|dev:HWE-WTR) ;; *) continue ;; esac
      [ $F = 1 ] || printf ','; F=0
      printf '{"ip":"%s","type":"%s","serial":"%s","firmware":"%s"}' "$(basename "$f")" "$TY" "$(sed -n 's/.*"serial" *: *"\([0-9A-Fa-f]*\)".*/\1/p' "$f")" "$(sed -n 's/.*"firmware_version" *: *"\([0-9A-Za-z.]*\)".*/\1/p' "$f")"; done; }
    printf '{"ok":true,"net":"%s.0/24","found":[%s],"devices":[%s]}\n' "$NET" "$(lst p1)" "$(lst dev)"; rm -rf "$O" ;;
  import)
    [ "$HW_ON" = 1 ] || fail "Zet eerst HomeWizard aan"
    NOW=$(live) || fail "HomeWizard P1-meter ($HW_IP) niet bereikbaar"
    O=${TPWA_RUN:-/tmp}/tpwa-imp.$$; rm -rf "$O"; mkdir -p "$O" "$HWD"; TS=$(date +%s)
    # logger kolom rra van -> regels "epoch kolom waarde". Met zonnepanelen is elec_quantity_* het huisverbruik;
    # de netstand staat dan in *_orig. Die gebruiken als hij er is.
    g() { curl -s -m 40 "$TOON/hcb_rrd?action=getRrdData&loggerName=$1&rra=$3&readableTime=0&nullForNaN=1&from=$4" | tr ',{}' '\n\n\n' | sed -n "s/^ *\"\([0-9]\{9,10\}\)\" *: *\([0-9][0-9.]*\).*/\1 $2 \2/p"; }
    for r in "10yrdays $(( TS - 3650 * 86400 ))" "5yrhours $(( TS - 35 * 86400 ))"; do
      for x in lt:2 nt:3; do g elec_quantity_${x%:*}_orig ${x#*:} $r > "$O/x"; [ -s "$O/x" ] || g elec_quantity_${x%:*} ${x#*:} $r > "$O/x"; cat "$O/x" >> "$O/all"; done
      g elec_quantity_lt_produ 4 $r >> "$O/all"; g elec_quantity_nt_produ 5 $r >> "$O/all"; g gas_quantity 6 $r >> "$O/all"
    done
    [ -s "$O/all" ] || { rm -rf "$O"; fail "De Toon heeft geen meetgeschiedenis"; }
    FIRST=$(head -n 1 "$HWD/hour.csv" 2>/dev/null | cut -d, -f1); [ -n "$FIRST" ] || FIRST=$(( TS - TS % 3600 ))
    awk -v m="$FIRST" '$1<m && $1%3600==0{v[$1,$2]=$3; if(!($1 in s)){s[$1]=1}} END{for(t in s) if((t,2) in v && (t,3) in v && v[t,2]+v[t,3]>0) printf "%s,%.0f,%.0f,%.0f,%.0f,%s,\n", t, v[t,2], v[t,3], v[t,4]+0, v[t,5]+0, ((t,6) in v)?sprintf("%.0f",v[t,6]):""}' "$O/all" | sort -n -t, -k1,1 > "$O/new"
    N=$(wc -l < "$O/new" | tr -d ' '); [ "$N" -gt 0 ] || { rm -rf "$O"; fail "Geen oudere gegevens gevonden om over te nemen"; }
    # alleen als het dezelfde meter is: standen lopen door en het gat is niet onmogelijk groot (100 kWh per dag)
    { tail -n 1 "$O/new"; echo "$NOW"; } | awk -F, 'NR==1{t=$1;a=$2;b=$3} NR==2{d=($1-t)/86400+1; exit !($2>=a-1000&&$3>=b-1000&&($2+$3)-(a+b)<=d*100000)}' ||
      { rm -rf "$O"; fail "De meterstanden van de Toon sluiten niet aan op de P1-meter (andere meter of tarieven omgewisseld). Niets overgenomen."; }
    [ -f "$HWD/hour.csv" ] && cat "$HWD/hour.csv" >> "$O/new"; cp "$O/new" "$HWD/hour.csv.t" && mv "$HWD/hour.csv.t" "$HWD/hour.csv" || { rm -rf "$O"; fail "Schrijven mislukt (ruimte?)"; }
    rm -rf "$O"; printf '{"ok":true,"rows":%s}\n' "$N" ;;
  inject)
    ON=$(arg on); [ "$ON" = 0 ] || [ "$ON" = 1 ] || fail "on moet 0 of 1 zijn"
    if [ "$ON" = 1 ]; then
      [ "$HW_ON" = 1 ] || fail "Zet eerst HomeWizard aan"
      toon_ctl nxt >/dev/null || fail "Dit werkt alleen op een Toon 2"
      [ -L "${TPWA_ROOT:-}/qmf/qml/apps/toonmqtt" ] && fail "De app Toon MQTT staat op deze Toon en doet dit ook. Gebruik er maar één."
      L=$(live) || fail "HomeWizard P1-meter ($HW_IP) niet bereikbaar"
      mkdir -p "$HWR" "$HWD"; hw_inject "$L"; R=$?; [ $R = 0 ] || fail "De Toon nam de meterstanden niet aan (bxt, code $R)"
      wrconf 1 "$HW_IP" 1; mon_start
    else hw_inject_stop; wrconf "$HW_ON" "$HW_IP" 0; fi
    printf '{"ok":true,"inject":%s}\n' "$([ "$ON" = 1 ] && echo true || echo false)" ;;
  devs)
    O=${TPWA_RUN:-/tmp}/tpwa-hwd.$$; rm -rf "$O"; mkdir -p "$O"; n=0
    [ -f "$HWL" ] && while IFS=, read -r ip ty nm; do [ -n "$ip" ] || continue; n=$((n+1)); k=$(printf '%02d' $n)
      ( D=$(curl -s -m 3 "http://$ip/api/v1/data"); S=""; [ "$ty" = HWE-SKT ] && S=$(curl -s -m 3 "http://$ip/api/v1/state")
        UP=false; [ -n "$(hw_num "$D" wifi_strength)$(hw_num "$D" active_power_w)$(hw_num "$D" total_liter_m3)" ] && UP=true
        q() { v=$(hw_num "$D" "$1"); echo "${v:-null}"; }; b() { echo "$S" | grep -q "\"$1\" *: *true" && echo true || echo false; }
        printf '{"ip":"%s","type":"%s","name":"%s","ok":%s,"on":%s,"lock":%s,"w":%s,"kwh":%s,"m3":%s,"lpm":%s}' "$ip" "$ty" "$(printf '%s' "$nm" | json)" $UP "$(b power_on)" "$(b switch_lock)" "$(q active_power_w)" "$(q total_power_import_kwh)" "$(q total_liter_m3)" "$(q active_liter_lpm)" > "$O/$k" ) & done < "$HWL"
    wait; printf '{"ok":true,"devs":['; F=1; for f in "$O"/*; do [ -f "$f" ] || continue; [ $F = 1 ] || printf ','; F=0; cat "$f"; done; printf ']}\n'; rm -rf "$O" ;;
  dev_add)
    IP=$(dec "$(arg ip)"); okip "$IP" || fail "Ongeldig adres"
    NM=$(dec "$(arg name)" | tr ',"\\' '   ' | cut -c1-40)
    A=$(curl -s -m 4 "http://$IP/api"); TY=$(echo "$A" | sed -n 's/.*"product_type" *: *"\([A-Z0-9-]*\)".*/\1/p')
    case "$TY" in HWE-SKT) NM=${NM:-Socket} ;; HWE-WTR) NM=${NM:-Watermeter} ;; "") fail "Geen antwoord van $IP" ;; *) fail "$TY wordt hier niet ondersteund" ;; esac
    curl -s -m 4 "http://$IP/api/v1/data" | grep -q 'wifi_strength' || fail "De lokale API van $IP staat uit. Zet hem aan in de HomeWizard Energy-app bij dit apparaat."
    [ "$(wc -l < "$HWL" 2>/dev/null || echo 0)" -lt 16 ] || fail "Maximaal 16 apparaten"
    { [ -f "$HWL" ] && awk -F, -v i="$IP" '$1!=i' "$HWL"; echo "$IP,$TY,$NM"; } > "$HWL.t" && mv "$HWL.t" "$HWL"; [ "$TY" = HWE-WTR ] && mon_start
    printf '{"ok":true,"type":"%s"}\n' "$TY" ;;
  dev_del)
    IP=$(dec "$(arg ip)"); okip "$IP" || fail "Ongeldig adres"
    [ -f "$HWL" ] && awk -F, -v i="$IP" '$1!=i' "$HWL" > "$HWL.t" && mv "$HWL.t" "$HWL"; echo '{"ok":true}' ;;
  switch)
    IP=$(dec "$(arg ip)"); ON=$(arg on); [ "$ON" = 0 ] || [ "$ON" = 1 ] || fail "on moet 0 of 1 zijn"
    # alleen sockets die in de app zijn toegevoegd
    [ -f "$HWL" ] && awk -F, -v i="$IP" '$1==i&&$2=="HWE-SKT"{f=1} END{exit !f}' "$HWL" || fail "Onbekende socket"
    V=false; [ "$ON" = 1 ] && V=true
    R=$(curl -s -m 5 -X PUT -H 'Content-Type: application/json' -d "{\"power_on\": $V}" "http://$IP/api/v1/state")
    echo "$R" | grep -q "\"power_on\" *: *$V" || fail "De socket nam het niet aan (vergrendeld of niet bereikbaar)"
    echo "{\"ok\":true,\"on\":$V}" ;;
  usage)
    [ "$HW_ON" = 1 ] || fail "HomeWizard staat uit"
    L=$(live) || fail "HomeWizard P1-meter ($HW_IP) niet bereikbaar"
    B=$(cat "$HWD/day0" 2>/dev/null); [ "${B%% *}" = "$(date +%Y%m%d)" ] || B=""
    # gasverbruik nu: verschil over het laatste uur (5-minutenregels), in dm³ per uur
    GH=$(awk -F, -v t="$(date +%s)" '$1>=t-3900 && $6!=""{if(f=="")f=$6; l=$6; lt=$1; if(ft=="")ft=$1} END{if(f!=""&&lt>ft)printf "%.0f", (l-f)*3600/(lt-ft)}' "$HWR/5min.csv" 2>/dev/null)
    echo "$L" | awk -F, -v b="$B" -v gh="$GH" -v mid="$(( $(date +%s) - $(date +%H | sed 's/^0//') * 3600 - $(date +%M | sed 's/^0//') * 60 - $(date +%S | sed 's/^0//') ))" '{
      t1=$2;t2=$3;e1=$4;e2=$5;g=$6;w=$7; split(b,x," ");
      if(b==""){x[2]=t1;x[3]=t2;x[4]=e1;x[5]=e2;x[6]=g}
      du=(t1+t2)-(x[2]+x[3]); dl=t1-x[2]; pu=(e1+e2)-(x[4]+x[5]); s=$1-mid; if(s<60)s=60
      printf "{\"ok\":true,\"result\":\"ok\",\"source\":\"homewizard\",\"time\":%d,", $1
      printf "\"powerUsage\":{\"value\":%d,\"avgValue\":%.1f,\"meterReading\":%d,\"meterReadingLow\":%d,\"dayUsage\":%d,\"dayLowUsage\":%d,\"isSmart\":1},", (w>0?w:0), du*3600/s, t2, t1, du, dl
      printf "\"powerProduction\":{\"value\":%d,\"avgValue\":%.1f,\"meterReading\":%d,\"meterReadingLow\":%d,\"dayUsage\":%d,\"dayLowUsage\":%d},", (w<0?-w:0), pu*3600/s, e2, e1, pu, e1-x[4]
      if(g!="") printf "\"gasUsage\":{\"value\":%s,\"meterReading\":%d,\"dayUsage\":%d,\"isSmart\":1}}\n", (gh==""?"null":gh), g, g-x[6]
      else printf "\"gasUsage\":null}\n" }' ;;
  rrd)
    LG=$(arg loggerName); RA=$(arg rra); FR=$(arg from); int "${FR:-0}" 0 9999999999 || fail "from"
    case "$LG" in
      water_*)   # HomeWizard-watermeter: stand in liter, stroom in liter per minuut
        case "$LG:$RA" in water_quantity:*hours) P=3600 ;; water_quantity:*days) P=86400 ;; water_flow:5min) P=300 ;; *) echo '{"ok":true,"data":{}}'; exit 0 ;; esac
        printf '{"ok":true,"data":{'
        if [ $P = 300 ]; then cat "$HWR/water5.csv" 2>/dev/null | awk -F, -v fr="${FR:-0}" '{t=$1-$1%300} t>=fr&&!(t in s){s[t]=1; if(n++)printf ","; printf "\"%d\":%s",t,$3}'
        else { cat "$HWD/waterhour.csv" 2>/dev/null; [ -s "$HWR/water" ] && echo "now,$(cat "$HWR/water")"; } | awk -F, -v p=$P -v fr="${FR:-0}" '$1=="now"{t=$2-$2%p+p;v=$3} $1!="now"{if($1%p!=0)next;t=$1;v=$2} v!=""&&t>=fr&&!(t in s){s[t]=1; if(n++)printf ","; printf "\"%d\":%s",t,v}'; fi
        printf '}}\n'; exit 0 ;;
    esac
    [ "$HW_ON" = 1 ] || fail "HomeWizard staat uit"
    case "$LG" in
      elec_quantity_lt|elec_quantity_lt_orig) C=2 ;; elec_quantity_nt|elec_quantity_nt_orig) C=3 ;; elec_quantity_lt_produ) C=4 ;; elec_quantity_nt_produ) C=5 ;;
      gas_quantity) C=6 ;; elec_produ_flow) C=-7 ;; elec_flow|elec_power) C=7 ;; *) echo '{"ok":true,"data":{}}'; exit 0 ;;
    esac
    case "$RA" in
      5min) F="$HWR/5min.csv"; P=300 ;;
      *hours) F="$HWD/hour.csv"; P=3600 ;;
      *days) F="$HWD/hour.csv"; P=86400 ;;
      *) echo '{"ok":true,"data":{}}'; exit 0 ;;
    esac
    # Toon-gewoonte: een vak heet naar zijn EINDtijd (dagen in UTC); het lopende vak krijgt de stand van nu
    NOW=$(live 2>/dev/null)
    printf '{"ok":true,"data":{'
    { [ -f "$F" ] && cat "$F"; [ -n "$NOW" ] && echo "now,$NOW"; } | awk -F, -v c="$C" -v p="$P" -v fr="$FR" '
      function val(  v){ if(c<0){v=$(-c); return v<0?-v:0} return $c }
      $1=="now"{ $0=substr($0,5); t=$1-$1%p+p; if(c<0||c==7) t=$1-$1%p; v=val(); if(v!=""&&t>=fr&&!(t in s)){ if(n++)printf ","; printf "\"%d\":%s", t, v }; next }
      { if(p==86400 && $1%86400!=0) next; t=$1; if(p==300) t=$1-$1%300; v=val(); if(v==""||t<fr||(t in s)) next; s[t]=1; if(n++)printf ","; printf "\"%d\":%s", t, v }'
    printf '}}\n' ;;
  *) fail "op niet toegestaan" ;;
esac
