#!/bin/sh
# cgi-bin/slim: uurprijzen (dynamisch contract) en slim schakelen (altijd met tok=<token>). Zie slim-common.sh.
#   op=prijs_get[&van=epoch]    instellingen, energiebelasting per jaar en de marktprijzen (zonder btw) per uur
#   op=prijs_set&aan=1&opslag=..&eb=..&aftrek=..&btw=0|1&limiet=..&dag=0|1&gopslag=..&geb=..&vast=..
#   op=prijs_haal               prijzen nu ophalen
#   op=regels                   regels met hun toestand, vermogen op de meter en de geplande uren
#   op=regel_set&id=(leeg=nieuw)&aan=..&soort=zon|goedkoop|blok|onder&type=hw|zw&dev=..&name=..&p1..p4&mina&van&tot
#   op=regel_del&id=..  op=regel_op&id=..  (hogere voorrang)  op=regel_door&id=..  (pauze opheffen)
#   op=log                      wat er geschakeld is
DIR=__DIR__
. "$DIR/cgi-common.sh"
. "$DIR/hw-common.sh"
. "$DIR/slim-common.sh"
json_hdr
check_access; recht slim "$(arg op)"
on() { return 1; }   # meldingen stuurt alleen de bewaking
bool() { [ "$1" = 1 ] && echo true || echo false; }
okid() { echo "$1" | grep -qE '^r[0-9]{1,4}$'; }
rule() { [ -f "$SC" ] && awk -F, -v i="$1" '$1==i{print;f=1;exit} END{exit !f}' "$SC"; }
# regel uit laten schakelen wat hij aan had staan (bij verwijderen, uitzetten of een ander apparaat)
loslaten() { [ -f "$SA/$1" ] || return 0; L=$(rule "$1") || return 0; IFS=, read -r _i _a _s ty dv nm _r <<E
$L
E
  sl_off "$1" "$ty" "$dv" "$nm" "$2" || fail "$nm kan nu niet worden uitgezet (niet bereikbaar). Probeer het zo nog eens."; }
mkdir -p "$SR" "$SA"; p_conf; hw_conf

case "$(arg op)" in
  prijs_get)
    V=$(arg van); int "${V:-0}" 0 9999999999 || fail "van"; V=${V:-$(( $(date +%s) - 172800 ))}
    lst() { awk -F, -v v="$V" '$1>=v{printf "%s\"%s\":%s", (n++?",":""), $1, $2+0}' "$1" 2>/dev/null; }
    tab() { echo "$1" | sed 's/\([0-9]*\):\([0-9.]*\)/"\1":\2/g; s/ /,/g'; }
    printf '{"ok":true,"on":%s,"opslag":%s,"eb":"%s","aftrek":%s,"btw":%s,"limiet":%s,"dag":%s,"gopslag":%s,"geb":"%s","vast":%s' "$(bool $P_ON)" "$P_OPS" "$P_EB" "$P_AFT" "$P_BTW" "$P_LIM" "$P_DAG" "$P_GOPS" "$P_GEB" "$P_VAST"
    printf ',"ebjaar":{%s},"gebjaar":{%s},"tijd":%s,"fout":"%s","uur":{%s},"gas":{%s}}\n' "$(tab "$EBE")" "$(tab "$EBG")" "$(T=$(cat "$PD/tijd" 2>/dev/null); echo "${T:-0}")" "$(cat "$PD/fout" 2>/dev/null | json)" "$(lst "$PD/uur.csv")" "$(lst "$PD/gas.csv")" ;;
  prijs_set)
    A=$(arg aan); [ "$A" = 0 ] || [ "$A" = 1 ] || fail "aan moet 0 of 1 zijn"
    n() { x=$(dec "$(arg $1)" | tr ',' '.'); x=${x:-$2}; [ -z "$x" ] || dcm "$x" 0 "$3" || fail "$4 klopt niet (0 tot $3 euro)"; printf '%s' "$x"; }
    # fail in een deelproces stopt alleen dat deelproces: daarom elk antwoord nakijken
    O="$A"; for k in "opslag 0 1 Opslag" "eb  1 Energiebelasting" "aftrek 0 1 Terugleverkosten" "btw" "limiet 0.20 2 Grens" "dag" "gopslag 0 2 Gasopslag" "geb  3 Energiebelasting-gas" "vast 0 20 Vaste-kosten"; do
      case "$k" in btw|dag) x=$(arg $k); [ "$x" = 1 ] || x=0 ;; "eb "*) x=$(n eb "" 1 "Energiebelasting") ;; "geb "*) x=$(n geb "" 3 "Energiebelasting gas") ;; *) set -- $k; x=$(n $1 $2 $3 "$4") ;; esac
      case "$x" in *'"ok":false'*) printf '%s\n' "$x"; exit 0 ;; esac; O="$O,$x"; done
    echo "$O" > "$PC.t" && mv "$PC.t" "$PC"; p_conf
    if [ "$P_ON" = 1 ]; then mon_start; p_need >/dev/null && { date +%s > "$SR/haal"; p_fetch; }; [ -f "$PD/hist" ] || ( p_hist </dev/null >/dev/null 2>&1 & ); fi
    printf '{"ok":true,"on":%s,"prijzen":%s}\n' "$(bool $P_ON)" "$(wc -l < "$PD/uur.csv" 2>/dev/null | tr -d ' ' | grep . || echo 0)" ;;
  prijs_haal)
    [ "$P_ON" = 1 ] || fail "Zet eerst uurprijzen aan"; T=$(cat "$SR/haal" 2>/dev/null); [ $(( $(date +%s) - ${T:-0} )) -ge 60 ] || fail "Net nog geprobeerd; wacht een minuut"
    date +%s > "$SR/haal"; p_fetch || fail "De prijzen zijn nu niet op te halen (internet?)"; echo '{"ok":true}' ;;
  regels)
    NOW=$(date +%s); NT=null; [ -f "$SR/net" ] && IFS=, read -r t w < "$SR/net" && [ $(( NOW - t )) -lt 300 ] && NT=$w
    printf '{"ok":true,"net":%s,"prijzen":%s,"monitor":%s,"regels":[' "$NT" "$(bool $P_ON)" "$(mon_alive && echo true || echo false)"; F=1; [ -s "$SC" ] && mon_start
    [ -f "$SC" ] && while IFS=, read -r id aan srt typ dev nm p1 p2 p3 p4 mina van tot; do okid "$id" || continue
      [ $F = 1 ] || printf ','; F=0; SI=$(cat "$SA/$id" 2>/dev/null); PZ=$(cat "$SR/$id.pauze" 2>/dev/null); [ "${PZ:-0}" -gt $NOW ] || PZ=0
      PL=""; [ $srt != zon ] && [ "$P_ON" = 1 ] && PL=$(sl_plan $srt $p1 $van $tot plan)
      printf '{"id":"%s","aan":%s,"soort":"%s","type":"%s","dev":"%s","name":"%s","p1":%s,"p2":%s,"p3":%s,"p4":%s,"mina":%s,"van":%s,"tot":%s,"sinds":%s,"pauze":%s,"fouten":%s,"plan":[%s]}' "$id" "$(bool $aan)" "$srt" "$typ" "$dev" "$(printf '%s' "$nm" | json)" $p1 $p2 $p3 $p4 $mina $van $tot "${SI:-0}" "${PZ:-0}" "$(cat "$SR/$id.fail" 2>/dev/null || echo 0)" "$PL"
    done < "$SC"; printf ']}\n' ;;
  regel_set)
    ID=$(arg id); [ -z "$ID" ] || { okid "$ID" && rule "$ID" >/dev/null || fail "Onbekende regel"; }
    A=$(arg aan); [ "$A" = 0 ] || A=1; S=$(arg soort); TY=$(arg type); DV=$(dec "$(arg dev)"); NM=$(dec "$(arg name)" | tr ',"\\' '   ' | cut -c1-40 | sed 's/^ *//; s/ *$//')
    case "$TY" in
      hw) [ -f "$HWL" ] && awk -F, -v i="$DV" '$1==i&&$2=="HWE-SKT"{f=1} END{exit !f}' "$HWL" || fail "Onbekende HomeWizard-socket" ;;
      zw) echo "$DV" | grep -qE '^[A-Za-z0-9-]{8,48}$' || fail "Ongeldige stekker" ;;
      *) fail "Kies een apparaat" ;; esac
    P1=$(dec "$(arg p1)" | tr ',' '.'); P2=$(arg p2); P3=$(arg p3); P4=$(arg p4); MA=$(arg mina); VN=$(arg van); TT=$(arg tot)
    P2=${P2:-5}; P3=${P3:-100}; P4=${P4:-5}; MA=${MA:-15}; VN=${VN:-0}; TT=${TT:-2400}
    case "$S" in
      zon) int "$P1" 50 20000 || fail "Teruglevering: 50 tot 20000 watt"; int "$P2" 1 60 && int "$P4" 1 60 || fail "Wachttijd: 1 tot 60 minuten"; int "$P3" 0 5000 || fail "Van het net: 0 tot 5000 watt" ;;
      goedkoop|blok) int "$P1" 1 23 || fail "Aantal uren: 1 tot 23" ;;
      onder) dcm "$P1" 0 2 || fail "Prijs: 0 tot 2 euro" ;;
      *) fail "Kies een soort regel" ;; esac
    int "$P2" 0 60 && int "$P3" 0 5000 && int "$P4" 0 60 && int "$MA" 0 720 || fail "Ongeldige waarde"
    VN=$(echo "$VN" | sed 's/^0*\(.\)/\1/'); TT=$(echo "$TT" | sed 's/^0*\(.\)/\1/')   # eerst: 0800 leest de rekenmachine van sh als achttallig
    for t in "$VN" "$TT"; do int "$t" 0 2400 && [ $(( $t % 100 )) -lt 60 ] || fail "Ongeldige tijd"; done
    if [ "$S" = goedkoop ] || [ "$S" = blok ]; then   # past het aantal uren in het tijdvak?
      U=$(( TT / 100 + (TT % 100 > 0) - VN / 100 )); [ $U -le 0 ] && U=$(( U + 24 )); [ "$P1" -le $U ] || fail "Zo veel uren passen niet in dit tijdvak"; fi
    NEW="$A,$S,$TY,$DV,${NM:-Apparaat},$P1,$P2,$P3,$P4,$MA,$VN,$TT"
    if [ -n "$ID" ]; then
      OLD=$(rule "$ID"); [ "$(echo "$OLD" | cut -d, -f4,5)" = "$TY,$DV" ] && [ "$A" = 1 ] || loslaten "$ID" "regel gewijzigd"
      # als bestand invoegen, niet via -v: awk zou er tekens in omzetten
      echo "$ID,$NEW" > "$SR/nieuw"; awk -F, -v i="$ID" -v f="$SR/nieuw" '$1==i{while((getline l < f)>0)print l;next} {print}' "$SC" > "$SC.t" && mv "$SC.t" "$SC"; sl_rm $ID.pauze $ID.cand $ID.imp
      [ -f "$SA/$ID.klaar" ] && rm -f "${SA:?}/${ID:?}.klaar"
    else
      [ "$(cat "$SC" 2>/dev/null | wc -l)" -lt 10 ] || fail "Maximaal 10 regels"
      N=$(awk -F, '{n=substr($1,2)+0;if(n>m)m=n} END{print m+1}' "$SC" 2>/dev/null); ID=r${N:-1}; sl_free $ID; sl_rm $ID.pauze $ID.uit; rm -f "${SA:?}/${ID:?}.klaar"; echo "$ID,$NEW" >> "$SC"; fi
    mon_start; printf '{"ok":true,"id":"%s"}\n' "$ID" ;;
  regel_del)
    ID=$(arg id); okid "$ID" && rule "$ID" >/dev/null || fail "Onbekende regel"
    loslaten "$ID" "regel verwijderd"; awk -F, -v i="$ID" '$1!=i' "$SC" > "$SC.t" && mv "$SC.t" "$SC"; sl_free "$ID"; sl_rm $ID.pauze $ID.uit; rm -f "${SA:?}/${ID:?}.klaar"; echo '{"ok":true}' ;;
  regel_op)
    ID=$(arg id); okid "$ID" && rule "$ID" >/dev/null || fail "Onbekende regel"
    awk -F, -v i="$ID" '{a[NR]=$0;if($1==i)k=NR} END{if(k>1){t=a[k-1];a[k-1]=a[k];a[k]=t} for(j=1;j<=NR;j++)print a[j]}' "$SC" > "$SC.t" && mv "$SC.t" "$SC"; echo '{"ok":true}' ;;
  regel_door)
    ID=$(arg id); okid "$ID" || fail "Onbekende regel"; sl_rm $ID.pauze; [ -f "$SA/$ID.klaar" ] && rm -f "${SA:?}/${ID:?}.klaar"; echo '{"ok":true}' ;;
  log) printf '{"ok":true,"log":"%s"}\n' "$([ -f "$SL" ] && tail -n 80 "$SL" | json)" ;;
  *) fail "op niet toegestaan" ;;
esac
