#!/bin/sh
# cgi-bin/thuis: wie is er thuis, en de verwarming op Weg als iedereen weg is.
#   op=get                            instellingen, personen en toestand
#   op=erbij&naam=..                  de telefoon die dit vraagt toevoegen (alleen thuis op de wifi)
#   op=weg&id=..                      iemand verwijderen          op=naam&id=..&naam=..
#   op=set&aan=0|1&min=20&vv=0|1      instellingen
#   op=stand&k=<sleutel>&stand=weg|onderweg|thuis     zonder token: voor een snelkoppeling op de telefoon van die persoon
DIR=__DIR__
. "$DIR/cgi-common.sh"; . "$DIR/hw-common.sh"; . "$DIR/slim-common.sh"; . "$DIR/klimaat-common.sh"; . "$DIR/thuis-common.sh"
json_hdr
js() { printf '%s' "$1" | json; }; naam() { dec "$1" | sed 's/[,"\\]//g' | cut -c1-24; }
if [ "$(arg op)" = stand ]; then
  # de sleutel hoort bij een persoon en kan alleen dit: melden dat die weg is of eraan komt
  K=$(arg k); echo "$K" | grep -qE '^[0-9a-f]{20}$' || fail "sleutel"; L=$(grep ",$K\$" "$THL" 2>/dev/null | head -n 1); [ -n "$L" ] || fail "onbekende sleutel"
  S=$(arg stand); I=${L%%,*}; mkdir -p "$THR"
  case "$S" in weg|onderweg) echo "$(date +%s) $S" > "$THR/$I.meld" ;; thuis) th_rm "$I.meld"; date +%s > "$THR/$I.gezien" ;; *) fail "stand: weg, onderweg of thuis" ;; esac
  [ "$(tc AAN 0)" = 1 ] || { echo '{"ok":true,"tekst":"Genoteerd, maar de regeling staat uit in de app"}'; exit 0; }
  case "$S" in weg) T="Tot straks" ;; onderweg) T="De Toon maakt het vast warm" ;; *) T="Welkom thuis" ;; esac; echo "{\"ok\":true,\"tekst\":\"$T\"}"; exit 0
fi
check_access; recht thuis "$(arg op)"
ID=$(arg id); [ -z "$ID" ] || echo "$ID" | grep -qE '^[0-9a-f]{8}$' || fail "id"
bewaar() { chmod 600 "$THL.t" && mv "$THL.t" "$THL"; }
case "$(arg op)" in
  get)
    mkdir -p "$THR"; M=$(th_mac "$REMOTE_ADDR"); S=$(cat "$THR/status" 2>/dev/null)
    printf '{"ok":true,"aan":%s,"min":%s,"vv":%s,"hier":%s,"staat":"%s","tekst":"%s","gewoon":"%s","keer":%s,"personen":[' "$(tc AAN 0)" "$(tc MIN 20)" "$(tc VV 0)" "$([ -n "$M" ] && echo true || echo false)" "$(js "$(echo "$S" | cut -d'|' -f1)")" "$(js "$(echo "$S" | cut -d'|' -f2)")" "$(th_gewoon)" "$([ -f "$THG" ] && wc -l < "$THG" | tr -d ' ' || echo 0)"
    f=""; [ -f "$THL" ] && while IFS=, read -r i n m p k; do [ -n "$i" ] || continue; EI=false; [ -n "$M" ] && [ "$m" = "$M" ] && EI=true
      # de sleutel van een ander ziet alleen de beheerder
      [ "$ROL" = beheer ] || [ $EI = true ] || k=""; G=$(cat "$THR/$i.gezien" 2>/dev/null); ER=false; th_er "$i" && ER=true
      printf '%s{"id":"%s","naam":"%s","ik":%s,"thuis":%s,"gezien":%s,"meld":"%s","sleutel":"%s"}' "$f" "$i" "$(js "$n")" $EI $ER "${G:-null}" "$(cut -d' ' -f2 "$THR/$i.meld" 2>/dev/null)" "$k"; f=","; done < "$THL"
    printf ']}\n' ;;
  erbij)
    N=$(naam "$(arg naam)"); [ -n "$N" ] || fail "Vul een naam in"; A=0; [ -f "$THL" ] && A=$(wc -l < "$THL"); [ "$A" -lt 8 ] || fail "Er is plek voor acht telefoons"
    M=$(th_mac "$REMOTE_ADDR"); [ -n "$M" ] || fail "Ik zie deze telefoon niet op de wifi. Open de app thuis op de wifi, via het adres van de Toon zelf (http), niet via Tailscale."
    grep -q ",$M," "$THL" 2>/dev/null && fail "Deze telefoon staat er al bij"
    X=$(dd if=/dev/urandom bs=32 count=1 2>/dev/null | md5sum | cut -c1-28); echo "$X" | grep -qE '^[0-9a-f]{28}$' || fail "Geen sleutel te maken"
    { cat "$THL" 2>/dev/null; echo "$(echo "$X" | cut -c1-8),$N,$M,$REMOTE_ADDR,$(echo "$X" | cut -c9-28)"; } > "$THL.t"; bewaar; echo '{"ok":true}' ;;
  weg) [ -n "$ID" ] || fail "id"; grep -v "^$ID," "$THL" > "$THL.t" 2>/dev/null; bewaar; th_rm "$ID.gezien" "$ID.meld"; echo '{"ok":true}' ;;
  naam) [ -n "$ID" ] || fail "id"; N=$(naam "$(arg naam)"); [ -n "$N" ] || fail "Vul een naam in"; awk -F, -v OFS=, -v i="$ID" -v n="$N" '$1==i{$2=n}{print}' "$THL" > "$THL.t"; bewaar; echo '{"ok":true}' ;;
  set)
    A=$(arg aan); A=${A:-$(tc AAN 0)}; M=$(arg min); M=${M:-$(tc MIN 20)}; V=$(arg vv); V=${V:-$(tc VV 0)}
    { [ "$A" = 0 ] || [ "$A" = 1 ]; } && { [ "$V" = 0 ] || [ "$V" = 1 ]; } || fail "aan en vv: 0 of 1"; int "$M" 10 120 || fail "Tussen 10 en 120 minuten"
    [ "$A" = 0 ] || [ -s "$THL" ] || fail "Voeg eerst minstens een telefoon toe"
    if [ "$A" = 1 ]; then hulp || fail "Het hulpprogramma ontbreekt op deze Toon"; mon_start; fi
    printf 'AAN=%s\nMIN=%s\nVV=%s\n' "$A" "$M" "$V" > "$THC.t" && mv "$THC.t" "$THC"
    # uitzetten: meteen terug naar het programma als wij de verwarming laag hielden
    [ "$A" = 1 ] || th_terug "uitgezet" || fail "Uitgezet, maar de Toon nam het programma nog niet aan. De bewaking probeert het elke minuut opnieuw."
    echo '{"ok":true}' ;;
  *) fail "op niet toegestaan" ;;
esac
