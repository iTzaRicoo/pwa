#!/bin/sh
# Gedeeld door de CGI's op poort 8099 (cgi-bin/bxt, cgi-bin/ts, cgi-bin/update).
# Toegang: alleen met het geheime token uit /mnt/data/toon-pwa/token. De app leest dat via
# tpwa.token op dezelfde website; een andere website kan dat bestand niet lezen (geen CORS),
# en dus ook geen opdrachten sturen.
DATA=${TPWA_DATA:-/mnt/data/toon-pwa}
json_hdr() { echo "Content-Type: application/json"; echo "Access-Control-Allow-Origin: *"; echo "Cache-Control: no-store"; echo; }
# foutmelding als JSON; aanhalingstekens, backslashes en regeleinden eruit (zonder tr-bereiken: BusyBox 1.27 leest die anders)
fail() { printf '{"ok":false,"error":"%s"}\n' "$(printf '%s' "$1" | tr '\n\r\t' '   ' | sed 's/["\\]//g' | cut -c1-300)"; exit 0; }
# processen zoeken via /proc: 'ps' op de Toon (procps) toont zonder opties alleen de eigen terminal en geen argumenten
pids() { for d in /proc/[0-9]*; do [ "${d#/proc/}" = "$$" ] && continue; c=$(tr '\000' ' ' < "$d/cmdline" 2>/dev/null); case "$c" in *"$1"*) echo "${d#/proc/}" ;; esac; done; }
arg() { echo "&$QUERY_STRING&" | sed -n "s/.*&$1=\([^&]*\)&.*/\1/p" | head -n1; }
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
  "$@" & p=$!; i=0
  while kill -0 $p 2>/dev/null; do [ $i -ge "$s" ] && { kill $p 2>/dev/null; return 124; }; sleep 1; i=$((i+1)); done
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
