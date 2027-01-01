#!/bin/sh
# cgi-bin/push: meldingen van de app zelf (altijd met tok=<token>).
#   op=get[&id=..]        openbare sleutel van deze Toon, of deze telefoon is aangemeld, en welke soorten uit staan
#   op=aan&ep=..&p=..&a=..&naam=..     deze telefoon aanmelden (gegevens uit de browser)
#   op=uit&id=..          deze telefoon afmelden
#   op=soort&id=..&uit=COLD,WEEKLY     soorten die deze telefoon niet wil
#   op=test&id=..         een proefmelding naar deze telefoon
#   op=lijst              alle telefoons (beheerder)      op=weg&id=..  een andere telefoon afmelden (beheerder)
DIR=__DIR__
. "$DIR/cgi-common.sh"
. "$DIR/push-common.sh"
json_hdr
check_access; recht push "$(arg op)"
hoeveel() { if [ -f "$PUC" ]; then wc -l < "$PUC" | tr -d " "; else echo 0; fi; }
js() { printf '%s' "$1" | json; }
ID=$(arg id); [ -z "$ID" ] || echo "$ID" | grep -qE '^[0-9a-f]{32}$' || fail "id"
regel() { [ -n "$ID" ] && grep "^$ID," "$PUC" 2>/dev/null | head -n 1; }
case "$(arg op)" in
  get)
    hulp || fail "Meldingen van de app zelf kunnen niet op dit apparaat"
    K=$("$HB" sleutel "$PUK" 2>/dev/null); echo "$K" | grep -qE '^[A-Za-z0-9_-]{87}$' || fail "De Toon kan geen sleutel maken (is de opslag vol?)"
    L=$(regel); printf '{"ok":true,"sleutel":"%s","aan":%s,"uit":"%s","aantal":%s}\n' "$K" "$([ -n "$L" ] && echo true || echo false)" "$(echo "$L" | cut -d, -f6)" "$(hoeveel)" ;;
  aan)
    EP=$(dec "$(arg ep)"); P=$(arg p); A=$(arg a); N=$(dec "$(arg naam)" | sed 's/[,"\\]//g' | cut -c1-40)
    pu_ok "$EP" || fail "Deze browser gebruikt een onbekende bezorgdienst"
    echo "$P" | grep -qE '^[A-Za-z0-9_-]{87}$' && echo "$A" | grep -qE '^[A-Za-z0-9_-]{22}$' || fail "De gegevens van de browser kloppen niet"
    hulp && [ -s "$PUK" ] || fail "De Toon heeft nog geen sleutel"
    # dezelfde telefoon opnieuw: de keuzes blijven
    O=$(grep -F ",$EP," "$PUC" 2>/dev/null | head -n 1); ID=$(echo "$O" | cut -d, -f1); U=$(echo "$O" | cut -d, -f6)
    [ -n "$ID" ] || { [ "$(hoeveel)" -lt 20 ] || fail "Er zijn al 20 telefoons aangemeld"; ID=$(printf '%s%s' "$EP" "$(date +%s)" | md5sum | cut -c1-32); }
    { grep -v "^$ID," "$PUC" 2>/dev/null; echo "$ID,$EP,$P,$A,$N,$U,$(echo "$WIE" | sed 's/,//g'),$(date +%F)"; } > "$PUC.t" && chmod 600 "$PUC.t" && mv "$PUC.t" "$PUC"; echo "{\"ok\":true,\"id\":\"$ID\"}" ;;
  uit) [ -n "$ID" ] || fail "id"; pu_weg "$ID"; echo '{"ok":true}' ;;
  weg) [ -n "$ID" ] || fail "id"; pu_weg "$ID"; echo '{"ok":true}' ;;
  soort)
    L=$(regel); [ -n "$L" ] || fail "Deze telefoon is niet aangemeld"; U=$(dec "$(arg uit)" | tr ',' ' '); echo "$U" | grep -qE '^[A-Z ]{0,200}$' || fail "soort"
    # een rookalarm komt altijd
    U=$(for x in $U; do [ "$x" = SMOKE ] || printf '%s ' "$x"; done); { grep -v "^$ID," "$PUC"; echo "$L" | awk -F, -v OFS=, -v u="${U% }" '{$6=u;print}'; } > "$PUC.t" && chmod 600 "$PUC.t" && mv "$PUC.t" "$PUC"; echo '{"ok":true}' ;;
  test)
    L=$(regel); [ -n "$L" ] || fail "Deze telefoon is niet aangemeld"; hulp || fail "Het hulpprogramma ontbreekt"; mkdir -p "$PUR"
    pu_een "$L" "" 4 "{\"t\":\"Je Toon\",\"b\":\"Meldingen werken. Dit is een proef van $(date +%H:%M).\",\"k\":\"TEST\",\"p\":3,\"u\":\"\",\"d\":$(date +%s)}"
    case $? in 0) echo '{"ok":true}' ;; 2) fail "De browser heeft de toestemming ingetrokken. Zet de meldingen opnieuw aan." ;; *) fail "Versturen lukt niet. Heeft de Toon internet?" ;; esac ;;
  lijst) printf '{"ok":true,"lijst":['; [ -f "$PUC" ] && awk -F, '{gsub(/["\\]/,"");printf "%s{\"id\":\"%s\",\"naam\":\"%s\",\"wie\":\"%s\",\"datum\":\"%s\"}", (n++?",":""), $1, $5, $7, $8}' "$PUC"; printf ']}\n' ;;
  *) fail "op niet toegestaan" ;;
esac
