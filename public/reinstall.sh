#!/bin/sh
# Herstelt alles wat Toon op Afstand buiten /mnt/data nodig heeft. Veilig om vaak te draaien.
#   sh reinstall.sh          alles controleren en zo nodig herstellen, diensten starten
#   sh reinstall.sh tile     alleen tile.json bijwerken (adres van de app voor de tegel op de Toon)
#
# Waarom: een firmware-update (via update-rooted) vervangt de systeemsoftware. Daarna kunnen
# /qmf/www/pwa, de regels in /etc/inittab en een oude app-map weg zijn. /mnt/data blijft altijd.
# De app staat daarom in /mnt/data/toon-pwa/app; dit script legt de rest opnieuw aan.
# Wie roept het aan: boot-update.sh bij elke start, en de tegel 'Op afstand' bij elke start van het
# Toon-scherm (via tsc: "external-toonopafstand"). update-rooted laat apps in /qmf/qml/apps staan en
# werkt alleen apps van ToonSoftwareCollective bij; de tegel overleeft een firmware-update dus en
# herstelt daarna zelf de rest. Met de hand kan ook: sh /mnt/data/toon-pwa/app/reinstall.sh
DIR="$(cd "$(dirname "$0")" && pwd -P)"
DATA=${TPWA_DATA:-/mnt/data/toon-pwa}; ROOT=${TPWA_ROOT:-}; INITTAB=${TPWA_INITTAB:-/etc/inittab}
WN=$(cat "$DATA/webname" 2>/dev/null | tr -cd 'A-Za-z0-9_-'); WN=${WN:-pwa}
WEB=$ROOT/qmf/www/$WN; QAPPS=$ROOT/qmf/qml/apps; LOG=${TPWA_RUN:-/tmp}/toon-pwa-reinstall.log
mkdir -p "$DATA"

# eigen IP-adres op het thuisnetwerk (wifi of kabel)
myip() {
  for i in wlan0 eth0 br0; do
    A=$(ifconfig "$i" 2>/dev/null | sed -n 's/.*inet addr:\([0-9.]*\).*/\1/p; s/.*inet \([0-9.]*\) .*/\1/p' | head -n1)
    [ -n "$A" ] && [ "$A" != 127.0.0.1 ] && { echo "$A"; return; }
  done
  ip -4 addr 2>/dev/null | sed -n 's/.*inet \([0-9.]*\)\/.*/\1/p' | grep -v '^127\.' | head -n1
}

# tile.json: wat de tegel op het Toon-scherm als QR-code toont
tile() {
  IP=$(myip); V=$(cat "$DIR/version.txt" 2>/dev/null)
  TSU=""; ST=""
  if [ -S "${TPWA_RUN:-/tmp}/tailscaled.sock" ] && [ -x "$DATA/ts/bin/tailscale" ]; then
    S=$("$DATA/ts/bin/tailscale" --socket="${TPWA_RUN:-/tmp}/tailscaled.sock" status --json --peers=false 2>/dev/null | tr -d '\n')
    ST=$(echo "$S" | sed -n 's/.*"BackendState": *"\([A-Za-z]*\)".*/\1/p')
    N=$(echo "$S" | sed -n 's/.*"Self": *{[^}]*"DNSName": *"\([a-z0-9.-]*\)\.".*/\1/p')
    if [ "$ST" = Running ] && [ -n "$N" ] && "$DATA/ts/bin/tailscale" --socket="${TPWA_RUN:-/tmp}/tailscaled.sock" serve status 2>/dev/null | grep -q 127.0.0.1:80; then TSU="https://$N/$WN/"; fi
  fi
  printf '{"lan":"%s","ts":"%s","tsState":"%s","version":"%s","time":%s}\n' "${IP:+http://$IP/$WN/}" "$TSU" "$ST" "$V" "$(date +%s)" > "$DATA/tile.json.t" && mv "$DATA/tile.json.t" "$DATA/tile.json"
}

addline() { grep -q "^$1:" "$INITTAB" 2>/dev/null && return 1; [ -s "$INITTAB" ] && [ "$(wc -l < "$INITTAB")" -ne "$(awk 'END{print NR}' "$INITTAB")" ] && echo >> "$INITTAB"; echo "$1:$2" >> "$INITTAB"; return 0; }

[ "$1" = tile ] && { tile; exit 0; }
{
  echo "$(date '+%F %T') reinstall $(cat "$DIR/version.txt" 2>/dev/null)"
  # 1. /qmf/www/<webnaam> wijst naar de app in /mnt/data (een oude echte map wordt eerst veiliggesteld)
  if [ -d "$WEB" ] && [ ! -L "$WEB" ]; then
    [ -f "$WEB/notify.conf" ] && [ ! -f "$DATA/notify.conf" ] && cp "$WEB/notify.conf" "$DATA/notify.conf"
    mv "$WEB" "$DATA/oude-installatie-$(date +%Y%m%d%H%M%S)"
  fi
  [ "$(readlink "$WEB" 2>/dev/null)" = "$DIR" ] || { mkdir -p "$(dirname "$WEB")"; rm -f "$WEB"; ln -s "$DIR" "$WEB"; echo "symlink $WEB -> $DIR"; }
  # 2. Toon-app (tegel met QR-code) als die in de release zit en nog niet of in een andere versie staat
  # Een nieuwere tegel (uit de ToonStore) blijft staan. Beheert de ToonStore de tegel en is hij weg, dan heeft
  # iemand hem daar verwijderd: niet terugzetten.
  if [ -f "$DATA/toonstore" ] && [ ! -e "$QAPPS/toonopafstand/version.txt" ]; then echo "tegel is via de ToonStore verwijderd"
  elif [ -d "$DIR/toon-app" ] && [ -d "$QAPPS" ]; then
    NV=$(cat "$DIR/toon-app/version.txt" 2>/dev/null); OV=$(cat "$QAPPS/toonopafstand/version.txt" 2>/dev/null)
    if [ -n "$NV" ] && [ "$NV" != "$OV" ] && awk -v a="$NV" -v b="${OV:-0}" 'BEGIN{n=split(a,x,".");split(b,y,".");for(i=1;i<=n;i++){if(x[i]+0>y[i]+0)exit 0;if(x[i]+0<y[i]+0)exit 1}exit 1}'; then
      rm -rf "${QAPPS:?}"/toonopafstand*; cp -r "$DIR/toon-app" "$QAPPS/toonopafstand-$NV"; ln -s "$QAPPS/toonopafstand-$NV" "$QAPPS/toonopafstand"
      cp "$DIR/cacert.pem" "$QAPPS/toonopafstand/" 2>/dev/null
      echo "Toon-app $NV geïnstalleerd"; [ -z "$ROOT" ] && touch "${TPWA_RUN:-/tmp}/tpwa-gui-restart"
    fi
  fi
  # 3. opstarten bij elke boot; Tailscale alleen als het geïnstalleerd is
  CH=0
  sed -i '/^tpwa:/d' "$INITTAB" 2>/dev/null
  addline tpwa "345:once:/bin/sh $DIR/boot-update.sh" && CH=1
  if [ -x "$DATA/ts/bin/tailscaled" ] && [ -f "$DATA/ts/run.sh" ]; then addline tpts "345:respawn:/bin/sh $DATA/ts/run.sh" && CH=1; fi
  [ $CH = 1 ] && [ "$INITTAB" = /etc/inittab ] && { init q 2>/dev/null || kill -HUP 1; }
  # 4. diensten: app-diensten (8099) en monitor
  sh "$DIR/update-server.sh"
  # monitor: draait er een oude (uit een andere map, bijv. v3.2 in /qmf/www/mob), dan die vervangen
  P=$(cat ${TPWA_RUN:-/tmp}/tpm.pid 2>/dev/null)
  if [ -n "$P" ] && kill -0 "$P" 2>/dev/null; then
    # na een update draait de oude bewaking nog in het geheugen: herkennen aan het versiebestand
    if ! tr '\000' ' ' < /proc/$P/cmdline 2>/dev/null | grep -q "$DIR/toon-monitor.sh" || [ "$(cat ${TPWA_RUN:-/tmp}/tpm.ver 2>/dev/null)" != "$(cat "$DIR/version.txt" 2>/dev/null)" ]; then
      kill "$P" 2>/dev/null; sleep 1; echo "bewaking vervangen door $(cat "$DIR/version.txt" 2>/dev/null)"; fi
  fi
  P=$(cat ${TPWA_RUN:-/tmp}/tpm.pid 2>/dev/null); { [ -n "$P" ] && kill -0 "$P" 2>/dev/null; } || (sh "$DIR/toon-monitor.sh" </dev/null >/dev/null 2>&1 &)
  tile
  # 5. Toon-scherm opnieuw laden als de tegel nieuw is (alleen de GUI, nooit de Toon zelf)
  if [ -f "${TPWA_RUN:-/tmp}/tpwa-gui-restart" ]; then rm -f "${TPWA_RUN:-/tmp}/tpwa-gui-restart"; sleep 2; killall -9 qt-gui 2>/dev/null; fi
  echo "$(date '+%F %T') klaar"
} >> "$LOG" 2>&1
