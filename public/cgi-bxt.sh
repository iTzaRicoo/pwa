#!/bin/sh
# bxt-brug voor de app: een vaste set BoxTalk-opdrachten op happ_thermstat/happ_usermsg, plus Boost.
# Deze instellingen hebben geen eigen URL op poort 80; de Toon-GUI (qt-gui) stuurt ze via BoxTalk.
# update-server.sh zet dit neer als cgi-bin/bxt (poort 8099; via Tailscale ook https://…/cgi-bin/bxt).
# Elke aanroep heeft tok=<token> nodig (zie cgi-common.sh). Overzicht van alle op's: ENDPOINTS.md.
DIR=__DIR__
. "$DIR/cgi-common.sh"
. "$DIR/hw-common.sh"
json_hdr
check_access; recht bxt "$(arg op)"

BXT=${BXT_BIN:-/qmf/bin/bxt}; [ -x "$BXT" ] || BXT=/HCBv2/bin/bxt
TOON=${TOON_LOCAL:-http://127.0.0.1}
OP=$(arg op)
T="-d :happ_thermstat -s Thermostat"
RD=0   # 1 = lezen: dan moet bxt op het antwoord wachten en het tonen
info() { curl -s -m 8 "$TOON/happ_thermstat?action=getThermostatInfo"; }
val() { echo "$1" | sed -n "s/.*\"$2\": *\"\{0,1\}\([-0-9]*\)\"\{0,1\}.*/\1/p"; }

case "$OP" in
  ping) echo '{"ok":true,"op":"ping","out":"pong"}'; exit 0 ;;
  # Boost: tijdelijk warmer; toon-monitor.sh zet het na afloop terug (ook als de app dicht is)
  Boost)
    D=$(arg delta); M=$(arg min); D=${D:-100}; M=${M:-60}
    int "$D" 50 300 || fail "delta 50..300"; int "$M" 15 240 || fail "min 15..240"
    # de monitor zet de Boost terug; zonder monitor geen Boost (anders blijft hij voor altijd staan)
    if ! mon_alive; then
      mon_start; sleep 2
      mon_alive || fail "De bewaking draait niet, dus Boost kan niet vanzelf stoppen. Herstart de Toon of de app-diensten."
    fi
    J=$(info); SP=$(val "$J" currentSetpoint); PS=$(val "$J" programState); AS=$(val "$J" activeState)
    [ -n "$SP" ] || fail "thermostaat niet te lezen"
    [ -f "$DATA/boost" ] && { SP=$(cut -d' ' -f4 "$DATA/boost"); PS=$(cut -d' ' -f5 "$DATA/boost"); AS=$(cut -d' ' -f6 "$DATA/boost"); }
    N=$((SP + D)); [ $N -gt 3000 ] && N=3000
    curl -s -m 8 "$TOON/happ_thermstat?action=setSetpoint&Setpoint=$N" | grep -q '"result" *: *"ok"' || fail "De Toon nam de temperatuur niet aan"
    E=$(( $(date +%s) + M * 60 ))
    echo "$E $N $D $SP $PS $AS" > "$DATA/boost"
    echo "{\"ok\":true,\"op\":\"Boost\",\"end\":$E,\"target\":$N}"; exit 0 ;;
  BoostStatus)
    if [ -f "$DATA/boost" ]; then read E N D SP PS AS < "$DATA/boost"; echo "{\"ok\":true,\"op\":\"BoostStatus\",\"active\":true,\"end\":$E,\"target\":$N,\"previous\":$SP}"
    else echo '{"ok":true,"op":"BoostStatus","active":false}'; fi; exit 0 ;;
  BoostStop)
    [ -f "$DATA/boost" ] || { echo '{"ok":true,"op":"BoostStop"}'; exit 0; }
    read E N D SP PS AS < "$DATA/boost"
    boost_terug "$TOON" "$SP" "$PS" "$AS" || fail "De Toon nam het niet aan. Probeer het nog eens, of zet de temperatuur zelf lager."
    rm -f "$DATA/boost"
    echo '{"ok":true,"op":"BoostStop"}'; exit 0 ;;
  # alles voor de pagina Ketel in een keer en tegelijk: op een Toon 1 drie in plaats van negen seconden
  GetKetel)
    [ -x "$BXT" ] || fail "bxt niet gevonden"
    x_w=${TPWA_RUN:-/tmp}/tpwa-ketel.$$; mkdir -p "$x_w" || fail "geen tijdelijke ruimte"; trap 'rm -rf "${x_w:?}"' EXIT
    for o in GetTempOffset GetDhwSettings GetChSettings GetBoilerType; do ( run_to 8 "$BXT" -c $T -n "$o" -r -w -1 > "$x_w/$o" 2>&1 ) & done; wait
    printf '{"ok":true,"op":"GetKetel"'
    for o in GetTempOffset GetDhwSettings GetChSettings GetBoilerType; do if grep -q '<.*>' "$x_w/$o" 2>/dev/null; then printf ',"%s":"%s"' "$o" "$(json < "$x_w/$o")"; else printf ',"%s":null' "$o"; fi; done; echo '}'; exit 0 ;;
  GetTempOffset|GetDhwSettings|GetChSettings|GetBoilerType|GetDeviceInformation) RD=1; set -- $T -n "$OP" ;;
  # de gegevens waarmee het Toon-scherm zelf werkt (alleen lezen)
  GetDataSet)
    RD=1
    case "$(arg name)" in
      thermostatInfo) set -- -d :happ_thermstat -s specific1 -n GetDataSet -a dataSet -v thermostatInfo ;;
      billingInfo|powerUsage|gasUsage) set -- -d :happ_pwrusage -s specific1 -n GetDataSet -a dataSet -v "$(arg name)" ;;
      *) fail "dataset niet toegestaan" ;;
    esac ;;
  AdjustTempOffset)
    V=$(dec "$(arg offset)")
    echo "$V" | grep -qE '^-?[0-9](\.[0-9])?$' || fail "offset ongeldig"
    awk -v v="$V" 'BEGIN{exit !(v>=-6 && v<=6)}' || fail "offset buiten -6..6"
    set -- $T -n AdjustTempOffset -a offset -v "$V" ;;
  SetPreheating)
    V=$(arg enable); [ "$V" = 0 ] || [ "$V" = 1 ] || fail "enable moet 0 of 1 zijn"
    set -- $T -n SetPreheating -a enable -v "$V" ;;
  SetDhwSettings)
    E=$(arg dhwEnabled); S=$(arg dhwSetpoint); set -- $T -n SetDhwSettings
    if [ -n "$E" ]; then [ "$E" = 0 ] || [ "$E" = 1 ] || fail "dhwEnabled"; set -- "$@" -a dhwEnabled -v "$E"; fi
    if [ -n "$S" ]; then int "$S" 30 65 || fail "dhwSetpoint 30..65"; set -- "$@" -a dhwSetpoint -v "$S"; fi
    [ -n "$E$S" ] || fail "niets te zetten" ;;
  SetChSettings)
    H=$(arg heatingType); M=$(arg maxHeaterTemp); R=$(arg maxHeatingRate)
    { [ "$H" = 0 ] || [ "$H" = 3 ]; } || fail "heatingType 0 of 3"; int "$M" 6 90 || fail "maxHeaterTemp 6..90"; int "$R" 1 8 || fail "maxHeatingRate 1..8"
    set -- $T -n SetChSettings -a heatingType -v "$H" -a maxHeaterTemp -v "$M" -a maxHeatingRate -v "$R" ;;
  Notify)
    # alleen stuurtekens eruit; letters met accenten (UTF-8) blijven staan
    X=$(dec "$(arg text)" | tr '\n\r\t' '   ' | sed 's/[[:cntrl:]]//g' | cut -c1-240); [ -n "$X" ] || fail "tekst leeg"; case "$X" in -*) X=" $X" ;; esac   # anders ziet bxt het als een optie
    set -- -d :happ_usermsg -s Notification -n CreateNotification -a type -v tsc -a subType -v notify -a text -v "$X" ;;
  *) fail "op niet toegestaan" ;;
esac
[ -x "$BXT" ] || fail "bxt niet gevonden"
# Opties zoals de app Toon MQTT ze op een echte Toon 2 gebruikt: -r -w -1 = op het antwoord wachten en
# het tonen. Geeft dat niets bruikbaars (andere bxt-versie), dan nog eens zonder die opties.
if [ $RD = 1 ]; then
  OUT=$(run_to 8 "$BXT" -c "$@" -r -w -1 2>&1); RC=$?
  case "$OUT" in *"<"*">"*) ;; *) O2=$(run_to 8 "$BXT" "$@" 2>&1); R2=$?; case "$O2" in *"<"*">"*) OUT=$O2; RC=$R2 ;; *) [ $RC -eq 0 ] && RC=1; [ -n "$OUT" ] || OUT="geen antwoord" ;; esac ;; esac
else
  OUT=$(run_to 10 "$BXT" "$@" 2>&1); RC=$?
fi
# printf in plaats van echo: dash (en andere sh) zou \n in de JSON omzetten
printf '{"ok":%s,"op":"%s","rc":%s,"out":"%s"}\n' "$([ $RC -eq 0 ] && echo true || echo false)" "$OP" "$RC" "$(printf '%s\n' "$OUT" | awk '{n+=length($0)+1; if(n>8000)exit; print}' | json)"
