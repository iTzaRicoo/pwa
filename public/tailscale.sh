#!/bin/sh
# Tailscale op de Toon zelf, zodat de app buitenshuis werkt zonder poorten open te zetten.
# Wordt aangestuurd door cgi-bin/ts (de knop "Buitenshuis" in de app); met de hand kan ook:
#   sh tailscale.sh install    downloaden, controleren, installeren en starten
#   sh tailscale.sh up         inloggen starten (geeft een inloglink in de app)
#   sh tailscale.sh serve      https://<toon>.<tailnet>.ts.net laten wijzen naar de app
#   sh tailscale.sh status     JSON met de toestand
#   sh tailscale.sh relogin    uitloggen en opnieuw koppelen (ander account)
#   sh tailscale.sh remove     alles weer verwijderen
#
# Ontwerp:
# - userspace-networking: geen TUN-device, geen iptables, geen DNS-wijzigingen op de Toon.
#   Verkeer van het tailnet komt binnen in tailscaled en gaat via 127.0.0.1 naar lighttpd (:80)
#   en naar de CGI's (:8099). De Toon zelf hoeft niets van het tailnet te bereiken.
# - Kernel < 3.2 (stock Toon 1: 2.6.36): Tailscale 1.80.3, de laatste die met Go 1.23 is gebouwd.
#   Go 1.24 en nieuwer vragen kernel 3.2. Nieuwere kernels: de actuele stabiele versie.
# - Downloads alleen met TLS-controle (eerst de certificaten van de Toon, anders cacert.pem van
#   de app) en daarna een sha256-controle.
# - Opstarten via een respawn-regel in /etc/inittab, zodat het na een herstart of crash vanzelf
#   weer draait.
DIR="$(cd "$(dirname "$0")" && pwd -P)"
# TPWA_*: alleen voor de testomgeving (test/scripts.test.sh); op de Toon niet zetten
DATA=${TPWA_DATA:-/mnt/data/toon-pwa}; TS=$DATA/ts; BIN=$TS/bin; INITTAB=${TPWA_INITTAB:-/etc/inittab}
PKGS=${TPWA_PKGS:-https://pkgs.tailscale.com}; GH=${TPWA_GH:-https://github.com}
R=${TPWA_RUN:-/tmp}; SOCK=$R/tailscaled.sock; PH=$R/tpts.phase; ER=$R/tpts.error; EN=$R/tpts.enable; LOG=$R/tpts.log
OLD=1.80.3; PIN=1.106.6
REPO=$(sed -n "s/.*repo: *'\([^']*\)'.*/\1/p" "$DIR/config.js" 2>/dev/null)
mkdir -p "$TS"

phase() { echo "$1" > $PH; echo "$(date '+%F %T') $1" >> $LOG; }
fail() { echo "$1" > $ER; phase fout; echo "$(date '+%F %T') FOUT: $1" >> $LOG; exit 1; }
tsc() { "$BIN/tailscale" --socket=$SOCK "$@"; }
# pkill/pgrep ontbreken in sommige BusyBox-versies
# processen zoeken via /proc: 'ps' op de Toon (procps) toont zonder opties alleen de eigen terminal en geen argumenten
pids() { for d in /proc/[0-9]*; do [ "${d#/proc/}" = "$$" ] && continue; c=$(tr '\000' ' ' < "$d/cmdline" 2>/dev/null); case "$c" in *"$1"*) echo "${d#/proc/}" ;; esac; done; }
pk() { for p in $(pids "$1"); do kill "$p" 2>/dev/null; done; return 0; }

# curl met TLS-controle: eerst de systeemcertificaten, bij een certificaatfout de meegeleverde bundel
dl() {
  curl -fsSL --retry 3 --connect-timeout 20 -m "${3:-900}" "$1" -o "$2" && return 0
  rc=$?; [ $rc -eq 60 ] || [ $rc -eq 77 ] || [ $rc -eq 35 ] || [ $rc -eq 51 ] || return $rc
  curl -fsSL --retry 3 --connect-timeout 20 -m "${3:-900}" --cacert "$DIR/cacert.pem" "$1" -o "$2"
}
kver() { echo "${TPWA_KVER:-$(uname -r)}" | awk -F'[.-]' '{print $1*1000+$2}'; }
memfree_mb() { awk '/^MemAvailable:/{a=$2} /^MemFree:/{f=$2} /^Buffers:/{b=$2} /^Cached:/{c=$2} END{print int((a?a:f+b+c)/1024)}' /proc/meminfo; }
diskfree_mb() { df -k "$1" 2>/dev/null | awk 'NR>1{v=$(NF-2)} END{print int(v/1024)}'; }

reinit() { if [ "$INITTAB" = /etc/inittab ]; then init q 2>/dev/null || kill -HUP 1; else (sh "$TS/run.sh" </dev/null >/dev/null 2>&1 &); fi; }
inittab_on() {
  grep -q '^tpts:' "$INITTAB" 2>/dev/null && { running || reinit; return 0; }
  [ -s "$INITTAB" ] && [ "$(wc -l < "$INITTAB")" -ne "$(awk 'END{print NR}' "$INITTAB")" ] && echo >> "$INITTAB"
  echo "tpts:345:respawn:/bin/sh $TS/run.sh" >> "$INITTAB"
  reinit
}
inittab_off() { sed -i '/^tpts:/d' "$INITTAB"; [ "$INITTAB" = /etc/inittab ] && { init q 2>/dev/null || kill -HUP 1; }; }

write_run() {
  cat > "$TS/run.sh" <<'RUN'
#!/bin/sh
# Gestart door init (respawn). Zuinig met geheugen: de Toon 1 heeft ongeveer 50 MB vrij.
T=__TS__
[ -x $T/bin/tailscaled ] || { sleep 3600; exit 0; }
for d in /proc/[0-9]*; do tr '\000' ' ' < $d/cmdline 2>/dev/null | grep -q "tailscaled --tun=userspace" && { sleep 60; exit 0; }; done
export GOGC=40 GOMEMLIMIT=${GOMEMLIMIT:-40MiB} SSL_CERT_FILE=$T/cacert.pem HOME=$T
exec $T/bin/tailscaled --tun=userspace-networking --statedir=$T/state --socket=__SOCK__ --port=41641 --no-logs-no-support >/dev/null 2>&1
RUN
  sed -i -e "s#__TS__#$TS#" -e "s#__SOCK__#$SOCK#" "$TS/run.sh"; chmod +x "$TS/run.sh"
}

running() { [ -S $SOCK ] && tsc version >/dev/null 2>&1 && tsc status --json --peers=false >/dev/null 2>&1; }
wait_running() { i=0; while [ $i -lt ${1:-60} ]; do [ -S $SOCK ] && tsc status --json --peers=false >/dev/null 2>&1 && return 0; sleep 1; i=$((i+1)); done; return 1; }

# Kernel < 3.2: 1.80.3 (laatste Tailscale met Go 1.23). Anders de actuele stabiele versie.
pickver() {
  if [ "$(kver)" -lt 3002 ]; then VER=$OLD; else
    VER=$PIN; dl "$PKGS/stable/?mode=json" $R/tpts.json 60 2>/dev/null &&
      V=$(sed -n 's/.*"TarballsVersion": *"\([0-9.]*\)".*/\1/p' $R/tpts.json | head -n1) && [ -n "$V" ] && VER=$V
  fi
}

# Bijwerken zonder opnieuw in te loggen (inloggegevens staan in $TS/state). Door de monitor dagelijks aangeroepen.
do_update() {
  [ -x "$BIN/tailscaled" ] || { echo "niet geïnstalleerd"; return 0; }
  pickver; CUR=$("$BIN/tailscale" version 2>/dev/null | head -n1 | tr -d ' ')
  [ -n "$CUR" ] && [ "$CUR" = "$VER" ] && { echo "up-to-date ($CUR)"; return 0; }
  echo "$(date '+%F %T') Tailscale bijwerken: $CUR -> $VER" >> $LOG
  P=$(cat $PH 2>/dev/null); do_install; [ -n "$P" ] && [ "$(cat $PH 2>/dev/null)" = fout ] && return 1; return 0
}

do_install() {
  rm -f $ER $EN; phase controleren
  case "${TPWA_ARCH:-$(uname -m)}" in arm*) ;; *) fail "Onbekende processor: $(uname -m)" ;; esac
  type curl >/dev/null 2>&1 || fail "curl ontbreekt op de Toon"
  type sha256sum >/dev/null 2>&1 || fail "sha256sum ontbreekt op de Toon"
  pickver
  echo "$VER" > $TS/target-version
  MEM=$(memfree_mb); [ "$MEM" -ge 35 ] || fail "Te weinig vrij geheugen op de Toon (${MEM} MB, nodig: 35 MB)."
  FREE=$(diskfree_mb "$DATA")
  # tijdelijke plek voor de download: RAM als dat ruim kan, anders /mnt/data
  if [ "$(memfree_mb)" -ge 110 ]; then TMP=/var/volatile/tmp/tpts-dl; else TMP=$DATA/.tpts-dl; fi
  rm -rf "$TMP" "$BIN.new"; mkdir -p "$TMP" "$BIN.new"

  phase downloaden
  SMALL=0
  # 1) een kleine gecombineerde build uit de eigen repo (zie .github/workflows/tailscale-klein.yml)
  if [ -n "$REPO" ] && dl "$GH/$REPO/releases/download/tailscale-$VER/tailscale-combined-arm.sha256" "$TMP/c.sha256" 60 2>/dev/null; then
    [ "$FREE" -ge 30 ] || fail "Te weinig ruimte op de Toon (${FREE} MB vrij, nodig: 30 MB)."
    dl "$GH/$REPO/releases/download/tailscale-$VER/tailscale-combined-arm" "$TMP/tailscale.combined" || fail "Download van Tailscale mislukt."
    phase controleren-download
    [ "$(sha256sum "$TMP/tailscale.combined" | cut -d' ' -f1)" = "$(cut -d' ' -f1 "$TMP/c.sha256")" ] || fail "Download is beschadigd (sha256 klopt niet)."
    mv "$TMP/tailscale.combined" "$BIN.new/tailscale.combined" && ln -sf tailscale.combined "$BIN.new/tailscale" && ln -sf tailscale.combined "$BIN.new/tailscaled"
    SMALL=1
  fi
  # 2) de officiële statische build
  if [ $SMALL = 0 ]; then
    NEED=75; [ "$TMP" = "$DATA/.tpts-dl" ] || NEED=45
    [ "$FREE" -ge $NEED ] || fail "Te weinig ruimte op de Toon (${FREE} MB vrij, nodig: ${NEED} MB). Maak ruimte of gebruik de kleine build (zie README)."
    U="$PKGS/stable/tailscale_${VER}_arm.tgz"
    dl "$U.sha256" "$TMP/t.sha256" 60 || fail "Controlebestand van Tailscale niet te downloaden. Heeft de Toon internet?"
    dl "$U" "$TMP/t.tgz" || fail "Download van Tailscale mislukt."
    phase controleren-download
    [ "$(sha256sum "$TMP/t.tgz" | cut -d' ' -f1)" = "$(cut -d' ' -f1 "$TMP/t.sha256")" ] || fail "Download is beschadigd (sha256 klopt niet)."
    phase uitpakken
    (cd "$TMP" && tar xzf t.tgz) || fail "Uitpakken mislukt (ruimte?)."
    rm -f "$TMP/t.tgz"
    mv "$TMP"/tailscale_*/tailscale "$TMP"/tailscale_*/tailscaled "$BIN.new/" || fail "Uitpakken mislukt."
  fi
  rm -rf "$TMP"; chmod +x "$BIN.new"/* 2>/dev/null
  phase testen
  "$BIN.new/tailscaled" --version >/dev/null 2>&1 || { rm -rf "$BIN.new"; fail "Tailscale start niet op deze Toon (kernel $(uname -r), $(uname -m))."; }
  pk "tailscaled --tun=userspace"; sleep 1
  rm -rf "$BIN.old"; [ -d "$BIN" ] && mv "$BIN" "$BIN.old"; mv "$BIN.new" "$BIN"; rm -rf "$BIN.old"
  cp "$DIR/cacert.pem" "$TS/cacert.pem" 2>/dev/null
  write_run
  phase starten
  inittab_on
  wait_running 90 || fail "Tailscale is geïnstalleerd maar start niet. Mogelijk te weinig geheugen."
  do_up
}

do_up() {
  rm -f $ER
  running || { inittab_on; wait_running 60 || fail "Tailscale draait niet."; }
  if tsc status --json --peers=false 2>/dev/null | grep -q '"BackendState": *"Running"'; then phase verbonden; do_serve; return; fi
  phase inloggen
  # 'up' wacht tot er is ingelogd; de inloglink komt in de status (AuthURL) en in de app
  pk "tailscale --socket=$SOCK up"
  ( tsc up --hostname=toon --accept-dns=false --accept-routes=false --timeout=0 >>$LOG 2>&1; \
    tsc status --json --peers=false 2>/dev/null | grep -q '"BackendState": *"Running"' && { echo verbonden > $PH; sh "$DIR/tailscale.sh" serve; } ) </dev/null >/dev/null 2>&1 &
}

do_serve() {
  running || fail "Tailscale draait niet."
  phase https
  rm -f $EN
  # met rechten voor gezinsleden gaat alles via de poortwachter (poortwachter.sh, 127.0.0.1:8098), die weet wie er vraagt
  DOEL=80; grep -q '^AAN=1$' "$DATA/gezin.conf" 2>/dev/null && { sh "$DIR/poortwachter.sh" ping || sh "$DIR/poortwachter.sh" start >>$LOG 2>&1; DOEL=8098; }
  # wees nu nog een andere weg (met of zonder poortwachter), dan eerst schoon beginnen: anders blijft /cgi-bin eromheen lopen
  AND=8098; [ $DOEL = 8098 ] && AND='80(99)?'
  tsc serve status 2>/dev/null | grep -qE "127\\.0\\.0\\.1:$AND(\$|[^0-9])" && tsc serve reset >>$LOG 2>&1
  # zonder ingeschakelde HTTPS-certificaten wacht 'serve' en geeft het een toestemmingslink
  ( tsc serve --bg --https=443 http://127.0.0.1:$DOEL >$R/tpts.serve 2>&1 ) </dev/null &
  P=$!; i=0
  while kill -0 $P 2>/dev/null && [ $i -lt 20 ]; do
    U=$(grep -o 'https://login.tailscale.com/[^ ]*' $R/tpts.serve | head -n1)
    [ -n "$U" ] && { echo "$U" > $EN; break; }
    sleep 1; i=$((i+1))
  done
  if kill -0 $P 2>/dev/null; then
    phase https-toestemming
    wait $P   # klaar zodra de gebruiker HTTPS heeft aangezet
    rm -f $EN
  fi
  [ $DOEL = 8098 ] || tsc serve --bg --https=443 --set-path=/cgi-bin http://127.0.0.1:8099/cgi-bin >>$LOG 2>&1
  if tsc serve status 2>/dev/null | grep -qE "127\.0\.0\.1:$DOEL(\$|[^0-9])"; then phase klaar; sh "$DIR/reinstall.sh" tile 2>/dev/null; else fail "HTTPS-doorverwijzing niet gelukt: $(tail -n3 $R/tpts.serve | tr '\n' ' ')"; fi
}

do_status() {
  I=false; [ -x "$BIN/tailscaled" ] && I=true
  R=false; running && R=true
  P=$(cat $PH 2>/dev/null); E=$(cat $ER 2>/dev/null | sed 's/"/\\"/g'); L=$(cat $EN 2>/dev/null)
  V=""; [ $I = true ] && V=$("$BIN/tailscale" version 2>/dev/null | head -n1)
  printf '{"installed":%s,"running":%s,"phase":"%s","error":"%s","enableUrl":"%s","version":"%s","target":"%s","kernel":"%s","arch":"%s","memFreeMB":%s,"diskFreeMB":%s' \
    $I $R "$P" "$E" "$L" "$V" "$(cat $TS/target-version 2>/dev/null)" "$(uname -r)" "$(uname -m)" "$(memfree_mb)" "$(diskfree_mb "$DATA")"
  if [ $R = true ]; then
    printf ',"serve":%s' "$(tsc serve status --json 2>/dev/null | tr -d '\n' | grep . || echo null)"
    printf ',"status":%s' "$(tsc status --json --peers=false 2>/dev/null | tr -d '\n')"
  fi
  printf '}\n'
}

case "$1" in
  install) do_install ;;
  update) do_update ;;
  up) do_up ;;
  serve) do_serve ;;
  status) do_status ;;
  relogin) rm -f $ER $EN; tsc logout >>$LOG 2>&1; sleep 2; do_up ;;
  remove) phase verwijderen; tsc logout >/dev/null 2>&1; inittab_off; pk "tailscaled --tun=userspace"; sleep 1
          rm -rf "$BIN" "$TS/state" "$TS/run.sh"; rm -f $PH $ER $EN; sh "$DIR/reinstall.sh" tile 2>/dev/null; echo "verwijderd" ;;
  *) echo "gebruik: sh tailscale.sh install|up|serve|status|relogin|remove" ;;
esac
