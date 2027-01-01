#!/bin/sh
# cgi-bin/gezin: wie mag wat (altijd met tok=<token>).
#   op=wie                       mijn eigen rechten: aan, rol, naam, via (tailscale of thuis)
#   op=code&code=1234&naam=..    de code van de beheerder invullen op deze telefoon; geeft een sleutel terug
#   op=get                       alles (alleen de beheerder)
#   op=set&aan=0|1&thuis=rol&alg=rol&l1=login&r1=rol&n1=naam...&code=1234    rechten instellen
#   op=vergeet&nr=1              een telefoon met de code weer vergeten (of nr=alle)
# Eerlijk: wie thuis op je wifi zit en weet hoe, kan de thermostaat van een geroote Toon altijd bereiken. Thuis zijn de
# rechten daarom een afspraak van de app; buitenshuis (via Tailscale) dwingt de poortwachter ze echt af.
DIR=__DIR__
. "$DIR/cgi-common.sh"
json_hdr
check_access; recht gezin "$(arg op)"
R=${TPWA_RUN:-/tmp}; js() { printf '%s' "$1" | json; }
hash() { printf '%s:%s' "$1" "$2" | sha256sum | cut -c1-64; }
toeval() { dd if=/dev/urandom bs=32 count=1 2>/dev/null | md5sum | cut -c1-32; }
rolok() { case "$1" in beheer|bedienen|kijken) return 0 ;; geen) [ "$2" = ook ] ;; *) return 1 ;; esac; }
# naam: geen komma's, aanhalingstekens of regeleinden
netjes() { dec "$1" | sed 's/[,"\\]//g' | cut -c1-40; }
ts_wie() { S=$("$DATA/ts/bin/tailscale" --socket="$R/tailscaled.sock" status --json --peers=true 2>/dev/null) || return 0
  echo "$S" | tr -d '\n' | sed -n 's/.*"User": *{\(.*\)}.*/\1/p' | sed 's/},/}\n/g' | sed -n 's/.*"LoginName": *"\([^"]*\)", *"DisplayName": *"\([^"]*\)".*/\1|\2/p' | grep -v '^tagged-devices' | head -n 12; }
case "$(arg op)" in
  wie) printf '{"ok":true,"aan":%s,"rol":"%s","wie":"%s","via":"%s"}\n' "$([ "$(gc AAN)" = 1 ] && echo true || echo false)" "$ROL" "$(js "$WIE")" "$VIA" ;;
  code)
    [ "$(gc AAN)" = 1 ] || fail "De rechten staan uit"
    # gokken heeft geen zin: na vijf keer fout een kwartier wachten
    N=$(cat "$R/tpwa-code.fout" 2>/dev/null); set -- $N; n=${1:-0}; t=${2:-0}; nu=$(date +%s); [ $((nu - t)) -ge 900 ] || [ $((nu - t)) -lt 0 ] && n=0
    [ "$n" -lt 5 ] || fail "Te vaak een verkeerde code. Probeer het over een kwartier opnieuw."
    C=$(dec "$(arg code)"); K=$(gc CODE); Z=${K%%:*}; [ -n "$K" ] || fail "Er is geen code ingesteld"
    if [ "$(hash "$Z" "$C")" != "${K#*:}" ]; then echo "$((n + 1)) $nu" > "$R/tpwa-code.fout"; sleep 1; fail "De code klopt niet"; fi
    rm -f "$R/tpwa-code.fout"; S=$(toeval); echo "$S" | grep -qE '^[0-9a-f]{32}$' || fail "Geen sleutel te maken"
    { tail -n 19 "$GS" 2>/dev/null; echo "$S,beheer,$(netjes "$(arg naam)"),$(date +%F)"; } > "$GS.t" && chmod 600 "$GS.t" && mv "$GS.t" "$GS"
    # wie via Tailscale binnenkomt moet ook bij de poortwachter beheerder zijn; die kijkt naar de naam, niet naar de code
    if [ "$VIA" = tailscale ] && echo "$TPWA_WIE" | grep -qE '^[A-Za-z0-9._%+@-]{3,120}$'; then { echo "$TPWA_WIE,beheer,$(netjes "$(arg naam)")"; awk -F, -v w="$TPWA_WIE" 'tolower($1)!=tolower(w)' "$GL" 2>/dev/null; } > "$GL.t" && chmod 600 "$GL.t" && mv "$GL.t" "$GL"; fi
    echo "{\"ok\":true,\"sleutel\":\"$S\"}" ;;
  get)
    printf '{"ok":true,"aan":%s,"code":%s,"thuis":"%s","ik":"%s","via":"%s","poort":%s,"lijst":[' "$([ "$(gc AAN)" = 1 ] && echo true || echo false)" "$([ -n "$(gc CODE)" ] && echo true || echo false)" "$(gc THUIS)" "$(js "$WIE")" "$VIA" "$(sh "$DIR/poortwachter.sh" ping && echo true || echo false)"
    [ -f "$GL" ] && awk -F, '{gsub(/["\\]/,"");printf "%s{\"login\":\"%s\",\"rol\":\"%s\",\"naam\":\"%s\"}", (n++?",":""), $1, $2, $3}' "$GL"; printf '],"bekend":['
    ts_wie | awk -F'|' '{gsub(/["\\]/,"");printf "%s{\"login\":\"%s\",\"naam\":\"%s\"}", (n++?",":""), $1, $2}'; printf '],"telefoons":['
    [ -f "$GS" ] && awk -F, '{gsub(/["\\]/,"");printf "%s{\"naam\":\"%s\",\"datum\":\"%s\"}", (n++?",":""), $3, $4}' "$GS"; printf ']}\n' ;;
  set)
    A=$(arg aan); { [ "$A" = 0 ] || [ "$A" = 1 ]; } || fail "aan moet 0 of 1 zijn"
    TH=$(arg thuis); TH=${TH:-beheer}; AL=$(arg alg); AL=${AL:-kijken}; rolok "$TH" || fail "Onbekend recht"; rolok "$AL" ook || fail "Onbekend recht"
    K=$(gc CODE); C=$(dec "$(arg code)")
    if [ -n "$C" ]; then echo "$C" | grep -qE '^[0-9]{4,12}$' || fail "De code moet uit 4 tot 12 cijfers bestaan"; Z=$(toeval); K="$Z:$(hash "$Z" "$C")"; rm -f "$GS"; fi
    # zonder code zou je jezelf kunnen buitensluiten
    [ "$A" = 0 ] || [ -n "$K" ] || fail "Kies eerst een code van minstens 4 cijfers, zodat jij altijd beheerder kunt zijn"
    : > "$GL.t"; i=1
    while [ $i -le 12 ]; do
      L=$(dec "$(arg l$i)"); RO=$(arg r$i); i=$((i + 1)); [ -n "$L" ] || continue
      echo "$L" | grep -qE '^[A-Za-z0-9._%+@-]{3,120}$' || { rm -f "$GL.t"; fail "Dit e-mailadres of account klopt niet: $(echo "$L" | cut -c1-40)"; }
      rolok "$RO" ook || { rm -f "$GL.t"; fail "Onbekend recht"; }; echo "$L,$RO,$(netjes "$(arg n$((i - 1)))")" >> "$GL.t"
    done
    # wie dit via Tailscale instelt mag zichzelf niet per ongeluk uitsluiten
    if [ "$A" = 1 ] && [ "$VIA" = tailscale ] && [ -n "$WIE" ] && ! grep -qiF "$WIE,beheer," "$GL.t"; then rm -f "$GL.t"; fail "Dan zou je jezelf buitensluiten: geef $WIE het recht beheren"; fi
    echo "*,$AL," >> "$GL.t"; chmod 600 "$GL.t"; mv "$GL.t" "$GL"; O=$(gc AAN)
    printf 'AAN=%s\nTHUIS=%s\nCODE=%s\n' "$A" "$TH" "$K" > "$GC.t" && chmod 600 "$GC.t" && mv "$GC.t" "$GC"
    # deze telefoon is vanaf nu beheerder
    S=""; [ "$A" = 1 ] && [ -n "$C" ] && { S=$(toeval); echo "$S,beheer,Deze telefoon,$(date +%F)" > "$GS"; chmod 600 "$GS"; }
    printf '{"ok":true,"aan":%s,"sleutel":"%s"}\n' "$([ "$A" = 1 ] && echo true || echo false)" "$S"
    # pas na het antwoord de weg van buiten omleggen: dit antwoord kan er zelf langs gaan
    [ "${O:-0}" = "$A" ] || ( ( sleep 2; sh "$DIR/poortwachter.sh" start; [ -x "$DATA/ts/bin/tailscale" ] && sh "$DIR/tailscale.sh" serve ) </dev/null >/dev/null 2>&1 & ) ;;
  vergeet) X=$(arg nr); if [ "$X" = alle ]; then rm -f "$GS"; else int "$X" 1 20 || fail "nr"; sed -i "${X}d" "$GS"; fi; echo '{"ok":true}' ;;
  *) fail "op niet toegestaan" ;;
esac
