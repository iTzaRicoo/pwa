#!/bin/sh
# Zet de vorige versie van de app terug. install.sh bewaart bij elke update de versie die er stond in
# /mnt/data/toon-pwa/app-vorige. Terugzetten wisselt de twee om: daarna staat de nieuwere versie in
# app-vorige, dus vooruit kan ook weer (of gewoon opnieuw bijwerken).
#   sh rollback.sh                    met de hand of vanuit de app (Menu > Over deze app)
#   sh rollback.sh auto "<reden>"     door install.sh, als de zelftest na een update faalt
# Instellingen in /mnt/data/toon-pwa blijven. Automatisch bijwerken (auto:true) gaat uit, anders zou
# de Toon bij de volgende start dezelfde versie meteen weer installeren.
DATA=${TPWA_DATA:-/mnt/data/toon-pwa}; APP=$DATA/app; PREV=$DATA/app-vorige; RUN=${TPWA_RUN:-/tmp}
LOG=$RUN/toon-pwa-install.log
say() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }
die() { say "TERUGZETTEN MISLUKT: $*"; exit 1; }
# nooit vanuit de map draaien die verwisseld wordt
case "$0" in "$APP"/*|"$PREV"/*) cp "$0" "$RUN/tpwa-rollback.sh" || die "kopie in $RUN lukt niet"; exec sh "$RUN/tpwa-rollback.sh" "$@" ;; esac
[ "$(id -u 2>/dev/null)" = 0 ] || [ -n "${TPWA_DATA:-}" ] || die "draai dit als root op de Toon"
[ -f "$PREV/index.html" ] && [ -f "$PREV/reinstall.sh" ] || die "er is geen vorige versie bewaard"
[ -f "$APP/index.html" ] || die "de huidige app ontbreekt in $APP"
NU=$(cat "$APP/version.txt" 2>/dev/null); OUD=$(cat "$PREV/version.txt" 2>/dev/null)
AUTO=false; [ "$1" = auto ] && AUTO=true; REDEN=$(printf '%s' "${2:-met de hand}" | tr '\n\r\t"\\' '     ' | cut -c1-200)
say "terugzetten: ${NU:-?} -> ${OUD:-?} ($REDEN)"
# 1. kent de versie waarnaar we teruggaan de stooklijn niet, dan eerst de ketel terugzetten zoals hij was
#    (anders blijft de laatst ingestelde maximale aanvoer staan zonder dat iets hem nog bijwerkt)
if [ -f "$APP/klimaat-common.sh" ] && [ -f "$APP/cgi-common.sh" ] && [ ! -f "$PREV/klimaat-common.sh" ]; then
  ( DIR=$APP; . "$APP/cgi-common.sh"; . "$APP/klimaat-common.sh"; klimaat_uit "terugzetten naar ${OUD:-de vorige versie}" ) >> "$LOG" 2>&1
fi
# kent die versie 'iedereen weg', de vakantiewacht en de rechten voor gezinsleden niet: de verwarming weer volgens het
# programma, en de weg van buiten weer rechtstreeks (zonder poortwachter is de app anders buitenshuis onbereikbaar)
RECHT=0
if [ -f "$APP/thuis-common.sh" ] && [ ! -f "$PREV/thuis-common.sh" ]; then
  ( DIR=$APP; on() { return 1; }; . "$APP/cgi-common.sh"; . "$APP/hw-common.sh"; . "$APP/slim-common.sh"; . "$APP/klimaat-common.sh"; . "$APP/thuis-common.sh"; th_terug "terugzetten naar ${OUD:-de vorige versie}"; [ -f "$DATA/vakantie.terug" ] && { th_zet 1 1; rm -f "$DATA/vakantie.terug"; } ) >> "$LOG" 2>&1
  grep -q '^AAN=1$' "$DATA/gezin.conf" 2>/dev/null && RECHT=1; sh "$APP/poortwachter.sh" stop
fi
# 2. instellingen uit de app-map meenemen
cp "$APP/config.js" "$PREV/config.js" 2>/dev/null
sed -i "s/auto: *true/auto:false/" "$PREV/config.js" 2>/dev/null
{ [ -f "$APP/climate.log" ] || [ -L "$APP/climate.log" ]; } && cp -P "$APP/climate.log" "$PREV/" 2>/dev/null
rm -f "$PREV/update.json"
# 3. in één keer wisselen
rm -rf "$APP.terug"
mv "$APP" "$APP.terug" || die "wisselen mislukt (1)"
mv "$PREV" "$APP" || { mv "$APP.terug" "$APP"; die "wisselen mislukt (2)"; }
# automatisch (zelftest faalde): de kapotte versie niet als 'vorige' aanbieden; met de hand: wel, zodat vooruit kan
if [ "$AUTO" = true ]; then rm -rf "$APP.terug"
else mv "$APP.terug" "$PREV" || say "let op: de nieuwere versie kon niet als vorige worden bewaard"; fi
chmod +x "$APP"/*.sh 2>/dev/null
printf '{"van":"%s","naar":"%s","tijd":%s,"auto":%s,"reden":"%s"}\n' "$NU" "$OUD" "$(date +%s)" "$AUTO" "$REDEN" > "$DATA/rollback.json"
# 4. diensten en bewaking van de teruggezette versie starten (de bewaking ziet de andere versie en herstart)
sh "$APP/reinstall.sh" && say "teruggezet: app ${OUD:-?} draait weer"
[ $RECHT = 1 ] && [ -x "$DATA/ts/bin/tailscale" ] && { sh "$APP/tailscale.sh" serve >/dev/null 2>&1; say "let op: deze versie kent geen rechten voor gezinsleden; iedereen met toegang kan nu alles"; }
exit 0
