#!/bin/sh
# Gedeeld door de CGI's op poort 8099 (cgi-bin/bxt, cgi-bin/ts, cgi-bin/update).
# Toegang: alleen met het geheime token uit /mnt/data/toon-pwa/token. De app leest dat via
# tpwa.token op dezelfde website; een andere website kan dat bestand niet lezen (geen CORS),
# en dus ook geen opdrachten sturen.
DATA=${TPWA_DATA:-/mnt/data/toon-pwa}
# De tijd hier. Op sommige Toons (gezien op een Toon 1) loopt de klok van de shell op Londense tijd, terwijl het scherm de goede tijd
# laat zien: meldingen, dagen en tijdvakken klopten dan een of twee uur niet. Geen zomertijdbestand nodig: de regel staat er voluit.
[ -z "$TZ" ] && [ "$(date +%z)" = +0000 ] && { TZ=CET-1CEST,M3.5.0,M10.5.0/3; export TZ; }
json_hdr() { echo "Content-Type: application/json"; echo "Access-Control-Allow-Origin: *"; echo "Cache-Control: no-store"; echo; }
# foutmelding als JSON; aanhalingstekens, backslashes en regeleinden eruit (zonder tr-bereiken: BusyBox 1.27 leest die anders)
fail() { printf '{"ok":false,"error":"%s"}\n' "$(printf '%s' "$1" | tr '\n\r\t' '   ' | sed 's/["\\]//g' | cut -c1-300)"; exit 0; }
# processen zoeken via /proc: 'ps' op de Toon (procps) toont zonder opties alleen de eigen terminal en geen argumenten
pids() { for d in /proc/[0-9]*; do [ "${d#/proc/}" = "$$" ] && continue; c=$(tr '\000' ' ' < "$d/cmdline" 2>/dev/null); case "$c" in *"$1"*) echo "${d#/proc/}" ;; esac; done; }
# zonder hulpprogramma's: die starten kost op een Toon 1 elke keer een paar honderdste seconde. Staat een naam er twee keer, dan telt de laatste
arg() { a_q="&$QUERY_STRING&"; case "$a_q" in *"&$1="*) a_q=${a_q##*"&$1="}; printf '%s\n' "${a_q%%&*}" ;; esac; }
# URL-decoderen; regeleinden worden spaties, zodat een controle met grep '^...$' altijd de hele waarde ziet
dec() { echo "$1" | awk 'BEGIN{for(i=0;i<256;i++)h[sprintf("%02X",i)]=i} {s=$0;gsub(/\+/," ",s);o="";while(match(s,/%[0-9A-Fa-f][0-9A-Fa-f]/)){o=o substr(s,1,RSTART-1) sprintf("%c",h[toupper(substr(s,RSTART+1,2))]);s=substr(s,RSTART+3)}print o s}' | tr '\n\r\t' '   ' | sed 's/ *$//'; }
int() { echo "$1" | grep -qE '^[0-9]+$' && [ "$1" -ge "$2" ] && [ "$1" -le "$3" ]; }
json() { awk 'BEGIN{ORS=""} {gsub(/\\/,"\\\\");gsub(/"/,"\\\"");gsub(/\t/," ");gsub(/[[:cntrl:]]/,"");if(NR>1)print "\\n";print}'; }
hostof() { echo "$1" | sed -e 's#^[a-z]*://##' -e 's#[:/].*##'; }
# opdracht met tijdslimiet, ook als 'timeout' ontbreekt
run_to() {
  s=$1; shift
  # de Toon 2 heeft geen 'timeout' (BusyBox 1.27.2): daar geldt altijd de lus hieronder
  if timeout 1 true 2>/dev/null; then timeout "$s" "$@"; return $?; fi   # toon-lint: ok alleen als timeout er is
  if timeout -t 1 true 2>/dev/null; then timeout -t "$s" "$@"; return $?; fi   # toon-lint: ok idem (oude BusyBox)
  s=$((s * 5)); "$@" & p=$!; i=0      # elke 0,2 s kijken: een antwoord na 1,4 s kost anders 2 s
  while kill -0 $p 2>/dev/null; do [ $i -ge "$s" ] && { kill $p 2>/dev/null; return 124; }; if usleep 200000 2>/dev/null; then i=$((i+1)); else sleep 1; i=$((i+5)); fi; done
  wait $p
}
# decimaal getal tussen twee grenzen
dcm() { echo "$1" | grep -qE '^[0-9]{1,6}(\.[0-9]{1,6})?$' && awk -v v="$1" -v a="$2" -v b="$3" 'BEGIN{exit !(v+0>=a+0 && v+0<=b+0)}'; }
# draait de bewaking? Zo niet: starten (bijv. na een geheugentekort)
mon_alive() { MP=$(cat "${TPWA_RUN:-/tmp}/tpm.pid" 2>/dev/null); [ -n "$MP" ] && kill -0 "$MP" 2>/dev/null; }
mon_start() { mon_alive || ( sh "$DIR/toon-monitor.sh" </dev/null >/dev/null 2>&1 & ); }
# firmware en model uit opkg
toon_ctl() { for f in ${TPWA_ROOT:-}/var/lib/opkg/info/base-$1-*.control ${TPWA_ROOT:-}/usr/lib/opkg/info/base-$1-*.control; do [ -f "$f" ] && { echo "$f"; return 0; }; done; return 1; }
check_access() {
  T=$(cat "$DATA/token" 2>/dev/null)
  [ -n "$T" ] || fail "geen token op de Toon; voer sh update-server.sh uit"
  [ "$(arg tok)" = "$T" ] || fail "geen toegang"
  # extra: als de browser een herkomst meestuurt, moet die bij deze Toon of bij Tailscale horen
  O=${HTTP_ORIGIN:-$HTTP_REFERER}
  if [ -n "$O" ]; then
    OH=$(hostof "$O"); HH=$(hostof "$HTTP_HOST")
    case "$OH" in "$HH"|*.ts.net|localhost|127.0.0.1) ;; *) fail "andere website" ;; esac
  fi
}
# ---- rechten voor gezinsleden (Menu > Gezinsleden). Staat dat uit, dan is iedereen beheerder, zoals altijd ----
#   $DATA/gezin.conf      AAN=0|1  THUIS=beheer|bedienen|kijken  CODE=<zout>:<sha256>   nooit als shell ingelezen
#   $DATA/gezin.csv       login,rol,naam   (wie via Tailscale komt; * = alle anderen)
#   $DATA/gezin.sleutels  sleutel,rol,naam,datum   (telefoons waarop de code is ingevuld)
GC=$DATA/gezin.conf; GL=$DATA/gezin.csv; GS=$DATA/gezin.sleutels
gc() { sed -n "s/^$1=\([A-Za-z0-9:]*\)\$/\1/p" "$GC" 2>/dev/null | head -n 1; }
# wie vraagt dit? Zet ROL en WIE. TPWA_ROL komt van de poortwachter (tpwa-httpd -r), die de naam van Tailscale krijgt;
# het is een omgevingsvariabele en kan dus niet door een bezoeker worden meegestuurd.
wie() {
  ROL=beheer; WIE=""; VIA=thuis
  [ "$(gc AAN)" = 1 ] || return 0
  if [ -n "$TPWA_ROL" ]; then ROL=$TPWA_ROL; WIE=$TPWA_WIE; VIA=tailscale; else ROL=$(gc THUIS); fi
  case "$ROL" in beheer|bedienen|kijken|geen) ;; *) ROL=kijken ;; esac
  # een telefoon waarop de code is ingevuld is beheerder, waar hij ook is
  x_s=$(arg sl); if echo "$x_s" | grep -qE '^[0-9a-f]{32}$' && x_l=$(grep "^$x_s," "$GS" 2>/dev/null | head -n 1) && [ -n "$x_l" ]; then ROL=beheer; [ -n "$WIE" ] || WIE=$(echo "$x_l" | cut -d, -f3); fi
  return 0
}
# wat heeft een opdracht nodig? Alles wat hier niet staat is beheer.
nodig() {
  case "$1:$2" in
    gezin:wie|gezin:code) echo geen ;;
    bxt:ping|bxt:BoostStatus|bxt:GetDataSet|bxt:GetTempOffset|bxt:GetDhwSettings|bxt:GetChSettings|bxt:GetBoilerType|bxt:GetKetel|bxt:GetDeviceInformation) echo kijken ;;
    ts:info|ts:sensors|app:tarief_get|app:selftest_laatste|hw:get|hw:rrd|hw:usage|hw:devs|slim:prijs_get|slim:regels|klimaat:get|thuis:get|waak:get|waak:dag|vakantie:get|push:get|push:aan|push:uit|push:soort|push:test) echo kijken ;;
    bxt:Boost|bxt:BoostStop|bxt:Notify|hw:switch|thuis:erbij|vakantie:set) echo bedienen ;;
    *) echo beheer ;;
  esac
}
# recht DIENST OPDRACHT: stopt met een nette melding als het niet mag
recht() {
  wie; case "$(nodig "$1" "$2"):$ROL" in geen:*|*:beheer|bedienen:bedienen|kijken:bedienen|kijken:kijken) return 0 ;; esac
  fail "Dat mag je niet met jouw rechten ($ROL). Vraag het de beheerder."
}
# eigen hulpprogramma (versleutelen van meldingen, kijken wie er thuis is): de juiste soort voor deze Toon, gecontroleerd
hulp() {
  HB=${TPWA_HULP:-}; [ -n "$HB" ] && return 0; HB=$DATA/bin/tpwa-hulp
  case "$(uname -m)" in arm*|aarch64) ;; *) return 1 ;; esac
  x_b=armv5; [ -e /lib/ld-linux-armhf.so.3 ] && x_b=armv7; [ -f "$DIR/bin/tpwa-hulp-$x_b" ] || return 1
  [ -x "$HB" ] && cmp -s "$DIR/bin/tpwa-hulp-$x_b" "$HB" && return 0
  (cd "$DIR/bin" && sha256sum -c tpwa-hulp.sha256 >/dev/null 2>&1) || return 1
  mkdir -p "$DATA/bin"; cp "$DIR/bin/tpwa-hulp-$x_b" "$HB.t" && chmod 755 "$HB.t" && mv "$HB.t" "$HB"
}
