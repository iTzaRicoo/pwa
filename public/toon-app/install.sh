#!/bin/sh
# Installeert of werkt Toon op Afstand bij. Draait als root op de Toon.
#   sh install.sh                 nieuwste release van GitHub (repo uit config.js, anders iTzaRicoo/pwa)
#   sh install.sh <map>           uit een uitgepakte release (map met index.html)
# Eenmalig vanaf een pc (SSH), bijvoorbeeld bij het rooten:
#   curl -fsSL https://raw.githubusercontent.com/iTzaRicoo/pwa/main/public/install.sh | sh
#
# Alles staat daarna in /mnt/data/toon-pwa (blijft bij firmware-updates); /qmf/www/pwa (of de naam van een bestaande map, bijv. mob) is een
# symlink. reinstall.sh legt de symlink, inittab-regels, Toon-app en diensten (opnieuw) aan.
DATA=${TPWA_DATA:-/mnt/data/toon-pwa}; APP=$DATA/app
HERE="$(cd "$(dirname "$0" 2>/dev/null)" 2>/dev/null && pwd -P)"
REPO=${TPWA_REPO:-$(sed -n "s/.*repo: *'\([^']*\)'.*/\1/p" "$APP/config.js" 2>/dev/null)}; REPO=${REPO:-iTzaRicoo/pwa}
GH=${TPWA_GHAPI:-https://api.github.com}
T=${TPWA_RUN:-/tmp}/tpwa-install; LOG=${TPWA_RUN:-/tmp}/toon-pwa-install.log
say() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }
die() { say "MISLUKT: $*"; rm -rf "$T"; exit 1; }
# TLS altijd controleren; Toons met verouderde certificaten gebruiken de meegeleverde bundel
CA=""; for c in "$APP/cacert.pem" "$HERE/cacert.pem" /qmf/qml/apps/toonopafstand/cacert.pem; do [ -f "$c" ] && { CA=$c; break; }; done
dl() {
  curl -fsSL -m "${3:-300}" "$1" -o "$2" && return 0
  rc=$?; [ -n "$CA" ] && { [ $rc -eq 60 ] || [ $rc -eq 77 ] || [ $rc -eq 35 ] || [ $rc -eq 51 ]; } && curl -fsSL -m "${3:-300}" --cacert "$CA" "$1" -o "$2"
}

[ "$(id -u 2>/dev/null)" = 0 ] || [ -n "${TPWA_DATA:-}" ] || die "draai dit als root op de Toon"
mkdir -p "$DATA"; rm -rf "$T"; mkdir -p "$T"
if [ -n "$1" ] && [ -d "$1" ]; then SRC=$(cd "$1" && pwd -P); say "installeren uit $SRC"
else
  say "nieuwste release van $REPO ophalen"
  dl "$GH/repos/$REPO/releases/latest" "$T/rel.json" 30 || die "GitHub niet bereikbaar (internet of certificaat)"
  TAG=$(grep '"tag_name"' "$T/rel.json" | head -n1 | sed 's/.*: *"\(.*\)".*/\1/'); TAR=$(grep '"tarball_url"' "$T/rel.json" | head -n1 | sed 's/.*: *"\(.*\)".*/\1/')
  [ -n "$TAR" ] || die "geen release gevonden voor $REPO"
  dl "$TAR" "$T/a.tgz" 300 || die "download mislukt"
  (cd "$T" && tar xzf a.tgz) || die "uitpakken mislukt"
  SRC=$(find "$T" -maxdepth 3 -type d -name public | head -n1)
  [ -f "$SRC/index.html" ] || SRC=$(dirname "$(find "$T" -maxdepth 2 -name index.html | head -n1)")
  [ -n "$TAG" ] && echo "$TAG" > "$SRC/version.txt"
  # een Toon-app naast public/ in de release meenemen
  TA=$(find "$T" -maxdepth 3 -type d -name toon-app | head -n1); [ -n "$TA" ] && [ ! -d "$SRC/toon-app" ] && cp -r "$TA" "$SRC/toon-app"
fi
for f in index.html sw.js config.js reinstall.sh update-server.sh cgi-common.sh hw-common.sh slim-common.sh toon-monitor.sh; do [ -f "$SRC/$f" ] || die "$f ontbreekt in de release; niets gewijzigd"; done

# nieuwe versie naast de oude klaarzetten en dan in één keer wisselen; instellingen blijven
rm -rf "$APP.new"; cp -r "$SRC" "$APP.new" || die "kopiëren mislukt (ruimte op /mnt/data?)"
[ -f "$APP/config.js" ] && cp "$APP/config.js" "$APP.new/config.js"
[ -f "$APP/climate.log" ] || [ -L "$APP/climate.log" ] && cp -P "$APP/climate.log" "$APP.new/" 2>/dev/null
# naam van de webmap: wat er al staat (bijv. /qmf/www/mob van een eerdere handmatige installatie),
# anders pwa. Bewaard in /mnt/data/toon-pwa/webname; de app blijft dus op hetzelfde adres.
WN=$(cat "$DATA/webname" 2>/dev/null | tr -cd 'A-Za-z0-9_-')
if [ -z "$WN" ]; then
  for d in ${TPWA_ROOT:-}/qmf/www/*/; do d=${d%/}; [ -L "$d" ] && continue
    [ -f "$d/cgi-common.sh" ] && [ -f "$d/toon-monitor.sh" ] && { WN=$(basename "$d"); break; }; done
fi
WN=${WN:-pwa}; echo "$WN" > "$DATA/webname"
# oude installatie in die map (v3.2 en ouder): instellingen meenemen
OLD=${TPWA_ROOT:-}/qmf/www/$WN
if [ -d "$OLD" ] && [ ! -L "$OLD" ]; then
  [ -f "$OLD/config.js" ] && cp "$OLD/config.js" "$APP.new/config.js"
  [ -f "$OLD/notify.conf" ] && [ ! -f "$DATA/notify.conf" ] && cp "$OLD/notify.conf" "$DATA/notify.conf"
fi
rm -rf "$APP.old"; [ -d "$APP" ] && mv "$APP" "$APP.old"; mv "$APP.new" "$APP" || { [ -d "$APP.old" ] && mv "$APP.old" "$APP"; die "wisselen mislukt"; }
# de versie die er stond bewaren om terug te kunnen (rollback.sh, Menu > Over deze app). Dezelfde versie
# opnieuw installeren laat een eerder bewaarde, oudere versie staan.
if [ -f "$APP.old/index.html" ] && [ "$(cat "$APP.old/version.txt" 2>/dev/null)" != "$(cat "$APP/version.txt" 2>/dev/null)" ]; then
  rm -rf "$DATA/app-vorige"; rm -f "$APP.old/update.json"
  mv "$APP.old" "$DATA/app-vorige" && say "vorige versie $(cat "$DATA/app-vorige/version.txt" 2>/dev/null) bewaard in $DATA/app-vorige"
fi
rm -rf "$APP.old" "$T"
chmod +x "$APP"/*.sh 2>/dev/null
say "app $(cat "$APP/version.txt" 2>/dev/null) staat in $APP"
sh "$APP/reinstall.sh" && say "klaar: open http://<ip-van-de-toon>/$WN/ (of scan de QR-code op de tegel 'Op afstand')"
# zelftest met de BusyBox van deze Toon. Faalt iets wezenlijks (syntaxfout, ontbrekend bestand of
# programma, app-diensten geven geen antwoord), dan automatisch de vorige versie terug.
if [ -f "$APP/selftest.sh" ]; then
  ST=$(sh "$APP/selftest.sh" kritiek 2>&1); RC=$?
  printf '%s\n' "$ST" >> "$LOG"
  if [ $RC -ge 2 ]; then
    if [ -f "$DATA/app-vorige/index.html" ]; then
      say "zelftest na installatie mislukt: vorige versie terugzetten"
      sh "$APP/rollback.sh" auto "zelftest na de update naar $(cat "$APP/version.txt" 2>/dev/null) mislukt: $(printf '%s\n' "$ST" | grep FOUT | head -n 3 | tr '\n' ' ')"
      exit 1
    fi
    say "zelftest na installatie mislukt (er is geen vorige versie om terug te zetten)"; exit 1
  fi
  say "zelftest na installatie: goed"
fi
