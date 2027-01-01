#!/bin/sh
# cgi-bin/app: ToonStore-apps beheren, meldingen instellen en het logboek lezen (altijd met tok=<token>).
#   op=apps                       geïnstalleerde ToonStore-apps, firmware, of tsc draait
#   op=repo                       de ToonStore-lijst (ToonRepo.xml van ToonSoftwareCollective, 1 uur bewaard)
#   op=apply&install=a-1.2,b-3.0&remove=c   installeren/bijwerken/verwijderen via tsc, zoals de ToonStore
#   op=notify_get | notify_set&… | notify_test
#   op=tarief_get | tarief_set&n=..&l=..&g=..&rn=..&rl=..&v=..   prijzen voor de kosten (euro, incl. btw)
#   op=verwijder&zeker=ja[&alles=1]  de app van de Toon halen (uninstall.sh)
#   op=logs                       laatste regels van de logbestanden
#   op=selftest                   zelftest op de Toon (selftest.sh json); op=selftest_laatste: laatste uitslag
#   op=vorige                     bewaarde vorige versie en de laatste keer terugzetten
#   op=terugzetten&zeker=ja       vorige versie terugzetten (rollback.sh)
DIR=__DIR__
. "$DIR/cgi-common.sh"
json_hdr
check_access; recht app "$(arg op)"
R=${TPWA_RUN:-/tmp}; QAPPS=${TPWA_ROOT:-}/qmf/qml/apps; NC=$DATA/notify.conf
tsc_running() { [ -n "$(pids /usr/bin/tsc)" ]; }
firmware() { for f in ${TPWA_ROOT:-}/var/lib/opkg/info/base-nxt-*.control ${TPWA_ROOT:-}/usr/lib/opkg/info/base-nxt-*.control ${TPWA_ROOT:-}/var/lib/opkg/info/base-qb2-*.control ${TPWA_ROOT:-}/usr/lib/opkg/info/base-qb2-*.control; do [ -f "$f" ] && { sed -n 's/^Version: *\([0-9.]*\).*/\1/p' "$f" | head -n1; return; }; done; }
isnxt() { for f in ${TPWA_ROOT:-}/var/lib/opkg/info/base-nxt-*.control ${TPWA_ROOT:-}/usr/lib/opkg/info/base-nxt-*.control; do [ -f "$f" ] && return 0; done; return 1; }
conf() { [ -f "$NC" ] && sed -n "s/^$1=\"\{0,1\}\([^\"]*\)\"\{0,1\}.*/\1/p" "$NC" | head -n1; }
tailj() { [ -f "$1" ] && tail -n "${2:-60}" "$1" | json; }

case "$(arg op)" in
  apps)
    B=false; { [ -s $R/tsc.command ] || [ -s $R/packages_to_install.txt ] || [ -s $R/packages_to_delete.txt ]; } && B=true
    T=false; tsc_running && T=true; N=false; isnxt && N=true
    printf '{"ok":true,"tsc":%s,"busy":%s,"firmware":"%s","nxt":%s,"apps":[' $T $B "$(firmware)" $N
    first=1
    for l in "$QAPPS"/*; do
      [ -L "$l" ] || continue; a=$(basename "$l"); echo "$a" | grep -qE '^[A-Za-z0-9_]+$' || continue
      v=$(head -n1 "$l/version.txt" 2>/dev/null | tr -cd '0-9.')
      [ $first = 1 ] || printf ','; first=0; printf '{"folder":"%s","version":"%s"}' "$a" "$v"
    done
    printf ']}\n' ;;
  repo)
    C=$R/tpwa-repo.xml
    if [ ! -s $C ] || [ $(( $(date +%s) - $(date -r $C +%s 2>/dev/null || echo 0) )) -gt 3600 ]; then
      U=https://raw.githubusercontent.com/ToonSoftwareCollective/toonstore_AppRepository/main/ToonRepo.xml
      curl -fsSL -m 30 "$U" -o $C.t 2>/dev/null || curl -fsSL -m 30 --cacert "$DIR/cacert.pem" "$U" -o $C.t 2>/dev/null || { rm -f $C.t; [ -s $C ] || fail "ToonStore-lijst niet te downloaden (internet?)"; }
      [ -s $C.t ] && mv $C.t $C
    fi
    printf '{"ok":true,"xml":"%s"}\n' "$(json < $C)" ;;
  apply)
    tsc_running || fail "Het tsc-script van de ToonStore draait niet; installeer of herstart de ToonStore op de Toon"
    { [ -s $R/tsc.command ] || [ -s $R/packages_to_install.txt ] || [ -s $R/packages_to_delete.txt ]; } && fail "Er loopt al een installatie; probeer het over een minuut opnieuw"
    I=$(dec "$(arg install)" | tr ',' ' '); D=$(dec "$(arg remove)" | tr ',' ' ')
    n=0; for p in $I; do echo "$p" | grep -qE '^[A-Za-z0-9_]+-[0-9][0-9.]*$' || fail "ongeldige app: $p"; n=$((n+1)); done
    for p in $D; do echo "$p" | grep -qE '^[A-Za-z0-9_]+$' || fail "ongeldige app: $p"; [ "$p" = toonstore ] && fail "de ToonStore zelf kan niet worden verwijderd"; done
    [ $n -le 3 ] || fail "maximaal drie apps tegelijk (zoals de ToonStore)"
    [ -n "$I$D" ] || fail "niets te doen"
    [ -n "$I" ] && echo $I > $R/packages_to_install.txt
    [ -n "$D" ] && for p in $D; do printf '%s-0 ' "$p"; done > $R/packages_to_delete.txt
    echo toonstore > $R/tsc.command
    echo "{\"ok\":true,\"op\":\"apply\",\"install\":\"$I\",\"remove\":\"$D\"}" ;;
  notify_get)
    U=$(conf NTFY_URL)
    printf '{"ok":true,"url":"%s"' "$U"
    for k in LOW_TEMP DROP LOW_PRESSURE LOW_BATTERY; do printf ',"%s":"%s"' $k "$(conf $k)"; done
    for k in SMOKE PRESSURE COLD DROPN BOILER METER WATER WEEKLY TS PRICE SLIM THUIS WACHT VAK; do v=$(conf NOTIFY_$k); printf ',"NOTIFY_%s":%s' $k "${v:-1}"; done
    printf '}\n' ;;
  notify_set)
    # alles streng controleren: notify.conf wordt door de monitor als shell ingelezen
    U=$(dec "$(arg url)")
    [ -z "$U" ] || echo "$U" | grep -qE '^https?://[A-Za-z0-9.-]+(:[0-9]+)?/[A-Za-z0-9_-]{6,64}$' || fail "Ongeldig adres; gebruik https://ntfy.sh/<topic> (letters, cijfers, - en _)"
    LT=$(arg LOW_TEMP); DR=$(arg DROP); LP=$(dec "$(arg LOW_PRESSURE)"); LB=$(arg LOW_BATTERY)
    int "${LT:-800}" 400 1600 || fail "LOW_TEMP 400..1600"; int "${DR:-150}" 50 500 || fail "DROP 50..500"
    dcm "${LP:-1.0}" 0.5 2 || fail "LOW_PRESSURE 0.5..2.0"; int "${LB:-20}" 5 50 || fail "LOW_BATTERY 5..50"
    {
      echo "# Ingesteld via de app ($(date '+%F %T')). Met de hand aanpassen mag ook."
      echo "NTFY_URL=\"$U\""; echo "LOW_TEMP=${LT:-800}"; echo "DROP=${DR:-150}"; echo "LOW_PRESSURE=${LP:-1.0}"; echo "LOW_BATTERY=${LB:-20}"
      for k in SMOKE PRESSURE COLD DROPN BOILER METER WATER WEEKLY TS PRICE SLIM THUIS WACHT VAK; do v=$(arg NOTIFY_$k); [ "$v" = 0 ] || v=1; echo "NOTIFY_$k=$v"; done
    } > "$NC.t" && mv "$NC.t" "$NC" && chmod 600 "$NC"
    echo '{"ok":true,"op":"notify_set"}' ;;
  notify_test)
    U=$(conf NTFY_URL); [ -n "$U" ] || fail "Eerst een meldingsadres instellen"
    M="Testbericht van je Toon ($(date '+%H:%M')). Meldingen werken."
    curl -s -m 15 -f -H "Title: Toon op Afstand" -d "$M" "$U" >/dev/null 2>&1 || curl -s -f -m 15 --cacert "$DIR/cacert.pem" -H "Title: Toon op Afstand" -d "$M" "$U" >/dev/null 2>&1 || fail "Versturen mislukt (internet of adres)"
    echo '{"ok":true,"op":"notify_test"}' ;;
  tarief_get)
    C=$DATA/tarief.csv; printf '{"ok":true,"set":%s,"p":[%s]}\n' "$([ -s "$C" ] && echo true || echo false)" "$([ -s "$C" ] && head -n 1 "$C" | grep -E '^[0-9.,]+$')" ;;
  tarief_set)   # n/l = stroom normaal/laag per kWh, g = gas per m³, rn/rl = teruglevering, v = vaste kosten per dag
    O=""; for k in n l g rn rl v; do x=$(dec "$(arg $k)" | tr ',' '.'); dcm "${x:-0}" 0 20 || fail "Prijs moet tussen 0 en 20 euro liggen"; O="$O${O:+,}${x:-0}"; done
    echo "$O" > "$DATA/tarief.csv.t" && mv "$DATA/tarief.csv.t" "$DATA/tarief.csv"; echo '{"ok":true,"op":"tarief_set"}' ;;
  verwijder)   # app van de Toon halen; alles=1: ook instellingen en meetgeschiedenis
    [ "$(arg zeker)" = ja ] || fail "Niet bevestigd"; [ "$(arg alles)" = 1 ] && X=alles || X=""
    cp "$DIR/uninstall.sh" "$R/tpwa-uninstall.sh" || fail "uninstall.sh ontbreekt"
    ( ( sleep 2; sh "$R/tpwa-uninstall.sh" $X ) </dev/null >/dev/null 2>&1 & ); echo '{"ok":true,"op":"verwijder"}' ;;
  logs)
    printf '{"ok":true'
    printf ',"meldingen":"%s"' "$(tailj $DATA/notify.log 40)"
    printf ',"slim":"%s"' "$(tailj $DATA/slim.log 60)"
    printf ',"tailscale":"%s"' "$(tailj $R/tpts.log 60)"
    printf ',"update":"%s"' "$(tailj /var/volatile/tmp/toon-pwa-update.log 40)"
    printf ',"installatie":"%s"' "$(tailj $R/toon-pwa-install.log 40)"
    printf ',"diensten":"%s"' "$(tailj $R/toon-pwa-server.log 30)"
    printf ',"herstel":"%s"' "$(tailj $R/toon-pwa-reinstall.log 30)"
    printf ',"toonstore":"%s"' "$(tailj /var/log/tsc 40)"
    printf '}\n' ;;
  selftest) sh "$DIR/selftest.sh" json 2>/dev/null; true ;;
  selftest_laatste) if [ -s "$DATA/selftest.json" ]; then cat "$DATA/selftest.json"; else echo '{"ok":true,"leeg":true}'; fi ;;
  vorige)
    V=$(cat "$DATA/app-vorige/version.txt" 2>/dev/null | tr -cd 'A-Za-z0-9._-'); [ -f "$DATA/app-vorige/index.html" ] || V=""
    RB=null; [ -s "$DATA/rollback.json" ] && RB=$(head -n 1 "$DATA/rollback.json")
    printf '{"ok":true,"nu":"%s","vorige":"%s","rollback":%s}\n' "$(cat "$DIR/version.txt" 2>/dev/null | tr -cd 'A-Za-z0-9._-')" "$V" "$RB" ;;
  terugzetten)
    [ "$(arg zeker)" = ja ] || fail "Niet bevestigd"
    [ -f "$DATA/app-vorige/index.html" ] || fail "Er is geen vorige versie bewaard"
    cp "$DIR/rollback.sh" "$R/tpwa-rollback.sh" || fail "rollback.sh ontbreekt"
    # na het antwoord starten: het terugzetten herstart ook deze webdienst
    ( ( sleep 2; sh "$R/tpwa-rollback.sh" ) </dev/null >/dev/null 2>&1 & )
    printf '{"ok":true,"op":"terugzetten","naar":"%s"}\n' "$(cat "$DATA/app-vorige/version.txt" 2>/dev/null | tr -cd 'A-Za-z0-9._-')" ;;
  *) fail "op niet toegestaan" ;;
esac
