#!/bin/sh
# poortwachter.sh start|stop|ping: de poortwachter voor de rechten van gezinsleden (Menu > Gezinsleden).
# Staan de rechten aan, dan gaat alles wat via Tailscale binnenkomt eerst langs tpwa-httpd op 127.0.0.1:8098. Die hoort van
# Tailscale wie het is en laat alleen door wat die persoon mag; het antwoord komt gewoon van de Toon zelf.
# Staan ze uit, dan is er geen poortwachter en loopt alles zoals altijd.
DIR="$(cd "$(dirname "$0")" && pwd -P)"; . "$DIR/cgi-common.sh"
PW=8098; RUN=${TPWA_RUN:-/tmp}; PP=$RUN/tpwa-poort.pid
leeft() { P=$(cat "$PP" 2>/dev/null); [ -n "$P" ] && tr '\000' ' ' 2>/dev/null < "/proc/$P/cmdline" | grep -q -- "-p $PW "; }
case "$1" in
  start)
    sh "$DIR/poortwachter.sh" stop; [ "$(gc AAN)" = 1 ] || exit 0
    H=${TPWA_POORT:-$DATA/bin/tpwa-httpd}
    if [ ! -x "$H" ]; then   # een Toon waarvan BusyBox zelf een webserver heeft gebruikt ons programma nog niet
      B=armv5; [ -e /lib/ld-linux-armhf.so.3 ] && B=armv7; (cd "$DIR/bin" && sha256sum -c tpwa-httpd.sha256 >/dev/null 2>&1) && mkdir -p "$DATA/bin" && cp "$DIR/bin/tpwa-httpd-$B" "$H" && chmod 755 "$H"; fi
    [ -x "$H" ] || { echo "$(date) poortwachter: programma ontbreekt"; exit 1; }
    "$H" -p $PW -h "$DATA/www8099" -a 127.0.0.1 -r "${TPWA_TOONPOORT:-80}" -g "$GL" >/dev/null 2>>"$RUN/toon-pwa-server.log" </dev/null & echo $! > "$PP"
    sleep 1; leeft || { echo "$(date) poortwachter start niet"; exit 1; }; echo "$(date) poortwachter draait" ;;
  stop) if leeft; then kill "$P" 2>/dev/null; for i in 1 2 3 4 5; do leeft || break; sleep 1; done; fi; rm -f "$PP" ;;
  ping) [ "$(gc AAN)" = 1 ] || exit 0; leeft; exit $? ;;
  *) echo "gebruik: sh poortwachter.sh start|stop|ping"; exit 2 ;;
esac
exit 0
