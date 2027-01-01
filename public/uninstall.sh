#!/bin/sh
# Verwijdert Toon op Afstand netjes van de Toon (als root). De Toon zelf herstart nooit, alleen het scherm.
#   sh uninstall.sh          app en diensten weg; instellingen en meetgeschiedenis blijven in /mnt/data/toon-pwa
#   sh uninstall.sh alles    ook de instellingen en meetgeschiedenis weg
# Vanuit de app: Menu > Over deze app > Verwijderen.
DATA=${TPWA_DATA:-/mnt/data/toon-pwa}; DIR=$DATA/app; ROOT=${TPWA_ROOT:-}; RUN=${TPWA_RUN:-/tmp}; INITTAB=${TPWA_INITTAB:-/etc/inittab}
[ "$(id -u 2>/dev/null)" = 0 ] || [ -n "${TPWA_DATA:-}" ] || { echo "draai dit als root"; exit 1; }
[ -f "$DIR/index.html" ] || { echo "Toon op Afstand staat niet in $DIR"; exit 1; }
L=$RUN/toon-pwa-uninstall.log; echo "$(date '+%F %T') verwijderen (${1:-instellingen blijven})" > "$L"
. "$DIR/cgi-common.sh"; . "$DIR/hw-common.sh"; . "$DIR/slim-common.sh"; on() { return 1; }
# 1. bewaking stoppen, dan wat zij aan hield uitzetten (stekkers van Slim schakelen, doorgeven aan het Toon-scherm)
P=$(cat "$RUN/tpm.pid" 2>/dev/null); [ -n "$P" ] && tr '\000' ' ' < "/proc/$P/cmdline" 2>/dev/null | grep -q toon-monitor.sh && kill "$P" 2>/dev/null
hw_conf; [ "$HW_INJ" = 1 ] && hw_inject_stop
# wat de stooklijn aan de ketel veranderde terugzetten (maximale aanvoertemperatuur van voor de stooklijn)
[ -f "$DIR/klimaat-common.sh" ] && { . "$DIR/klimaat-common.sh"; klimaat_uit "app verwijderd" >> "$L" 2>&1; }
# stond de verwarming op Weg omdat iedereen weg was, of waren we aan het opwarmen voor je terugkomst: het programma weer laten lopen
[ -f "$DIR/thuis-common.sh" ] && { . "$DIR/thuis-common.sh"; th_terug "app verwijderd" >> "$L" 2>&1; [ -f "$DATA/vakantie.terug" ] && { th_zet 1 1; rm -f "$DATA/vakantie.terug"; }; }
# een lopende Boost stopt anders nooit meer
[ -f "$DATA/boost" ] && { read -r _e _n _d SP PS AS < "$DATA/boost"; boost_terug "${TOON_LOCAL:-http://127.0.0.1}" "$SP" "$PS" "$AS" && echo "Boost beëindigd" >> "$L"; rm -f "$DATA/boost"; }
mkdir -p "$SR" "$SA"; [ -f "$SC" ] && while IFS=, read -r id aan srt typ dev nm rest; do [ -n "$id" ] && [ -f "$SA/$id" ] && sl_off "$id" "$typ" "$dev" "$nm" "app verwijderd" >> "$L" 2>&1; done < "$SC"
# 2. Tailscale en de app-diensten
[ -f "$DIR/poortwachter.sh" ] && sh "$DIR/poortwachter.sh" stop
[ -x "$DATA/ts/bin/tailscaled" ] && sh "$DIR/tailscale.sh" remove >> "$L" 2>&1
PORT=$(sed -n 's/.*updPort: *\([0-9]*\).*/\1/p' "$DIR/config.js"); PORT=${PORT:-8099}
for p in $(pids "httpd -p $PORT "); do kill "$p" 2>/dev/null; done
IPT=/usr/sbin/iptables; [ -x $IPT ] || IPT=$(which iptables 2>/dev/null)
[ -z "${TPWA_DATA:-}" ] && [ -n "$IPT" ] && for n in 192.168.0.0/16 10.0.0.0/8 172.16.0.0/12; do $IPT -D INPUT -p tcp -s $n --dport "$PORT" -j ACCEPT 2>/dev/null; done
# 3. opstartregels, webadres en tegel
sed -i '/^tpwa:/d; /^tpts:/d' "$INITTAB" 2>/dev/null; [ "$INITTAB" = /etc/inittab ] && { init q 2>/dev/null || kill -HUP 1; }
WN=$(cat "$DATA/webname" 2>/dev/null | tr -cd 'A-Za-z0-9_-'); W="$ROOT/qmf/www/${WN:-pwa}"; [ -L "$W" ] && [ "$(readlink "$W")" = "$DIR" ] && rm -f "$W"
T=0; for d in "$ROOT/qmf/qml/apps/toonopafstand" "$ROOT"/qmf/qml/apps/toonopafstand-*; do [ -L "$d" ] && { rm -f "$d"; T=1; continue; }; [ -f "$d/ToonopafstandApp.qml" ] && { rm -rf "${d:?}"; T=1; }; done
# 4. bestanden
if [ "$1" = alles ]; then rm -rf "${DATA:?}"
else for x in app app.old app-vorige www8099 bin ts token tile.json toonstore selftest.json rollback.json push.csv push.sleutel gezin.sleutels; do rm -rf "${DATA:?}/$x"; done; fi
echo "$(date '+%F %T') klaar" >> "$L"
[ $T = 1 ] && [ -z "$ROOT" ] && { sleep 1; killall -9 qt-gui 2>/dev/null; }
exit 0
