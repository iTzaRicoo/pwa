#!/bin/sh
# cgi-bin/ts: Tailscale instellen vanuit de app, en Toon-info voor Diagnose.
#   op=sensors   temperatuur, luchtvochtigheid, TVOC, eCO2 en licht van de Toon 2, ook zonder tsc-script
#   op=info | status | install | up | serve | relogin | remove   (altijd met tok=<token>)
DIR=__DIR__
. "$DIR/cgi-common.sh"
json_hdr
check_access; recht ts "$(arg op)"
bg() { ( sh "$DIR/tailscale.sh" "$1" >> ${TPWA_RUN:-/tmp}/tpts.log 2>&1 </dev/null & ) ; echo "{\"ok\":true,\"op\":\"$1\",\"started\":true}"; }
case "$(arg op)" in
  info)
    mon_start   # de app is open: meteen zorgen dat de bewaking draait
    M=onbekend; FW=""
    for f in /var/lib/opkg/info/base-nxt-*.control /usr/lib/opkg/info/base-nxt-*.control; do [ -f "$f" ] && { M=toon2; FW=$(sed -n 's/^Version: *\([0-9.]*\).*/\1/p' "$f" | head -n1); break; }; done
    [ $M = onbekend ] && for f in /var/lib/opkg/info/base-qb2-*.control /usr/lib/opkg/info/base-qb2-*.control; do [ -f "$f" ] && { M=toon1; FW=$(sed -n 's/^Version: *\([0-9.]*\).*/\1/p' "$f" | head -n1); break; }; done
    MEM=$(awk '/^MemAvailable:/{a=$2} /^MemFree:/{f=$2} /^Buffers:/{b=$2} /^Cached:/{c=$2} END{print int((a?a:f+b+c)/1024)}' /proc/meminfo)
    DISK=$(df -k "$DATA" 2>/dev/null | awk 'NR>1{v=$(NF-2)} END{print int(v/1024)}')
    UP=$(cut -d. -f1 /proc/uptime)
    BS=false; [ -f /var/volatile/tmp/boilervalues.txt ] && BS=true
    MO=false; P=$(cat ${TPWA_RUN:-/tmp}/tpm.pid 2>/dev/null); [ -n "$P" ] && kill -0 "$P" 2>/dev/null && MO=true
    CPU=$(awk '{printf "%.1f",($1>1000?$1/1000:$1)}' /sys/class/thermal/thermal_zone0/temp 2>/dev/null); LOAD=$(cut -d' ' -f1 /proc/loadavg)
    RSSI=$(PATH=$PATH:/usr/sbin:/sbin wpa_cli -i wlan0 signal_poll 2>/dev/null | sed -n 's/^RSSI=\(-\{0,1\}[0-9]*\)$/\1/p' | head -n1)
    TS=false; [ -n "$(pids /usr/bin/tsc)" ] && TS=true
    BK=$(ls -1t /mnt/data/toon-pwa-backups/config-*.xml 2>/dev/null | head -n1 | sed 's/.*config-\([0-9]*\)-\([0-9]*\)\.xml/\1 \2/')
    UZ=false; grep -q "^uitzicht" "${UZTAG:-/mnt/data/toonui.tag}" 2>/dev/null && UZ=true
    echo "{\"ok\":true,\"model\":\"$M\",\"firmware\":\"$FW\",\"kernel\":\"$(uname -r)\",\"uz\":$UZ,\"arch\":\"$(uname -m)\",\"memFreeMB\":$MEM,\"diskFreeMB\":${DISK:-0},\"uptime\":$UP,\"cpuTemp\":${CPU:-null},\"load\":${LOAD:-null},\"rssi\":${RSSI:-null},\"boilerstatusApp\":$BS,\"monitor\":$MO,\"tsc\":$TS,\"lastBackup\":\"$BK\",\"appDir\":\"$DIR\",\"time\":$(date +%s)}" ;;
  sensors)
    # zelfde bronnen en dezelfde omrekening als het tsc-script: de sensor zit in de warme Toon, dus de
    # luchtvochtigheid wordt omgerekend naar de kamertemperatuur (Magnus-formule)
    S=""; for d in ${TPWA_ROOT:-}/sys/bus/i2c/devices/3-0043 ${TPWA_ROOT:-}/sys/devices/soc0/soc/2100000.aips-bus/21f8000.i2c/i2c-3/3-0043; do [ -r "$d/temp" ] && [ -r "$d/humidity" ] && { S=$d; break; }; done
    [ -n "$S" ] || fail "Deze Toon heeft geen klimaatsensor (alleen Toon 2)"
    RT=$(curl -s -m 5 "${TOON_LOCAL:-http://127.0.0.1}/happ_thermstat?action=getThermostatInfo" | sed -n 's/.*"currentTemp": *"\{0,1\}\([0-9]*\).*/\1/p')
    LUX=""; for f in ${TPWA_ROOT:-}/sys/bus/i2c/devices/3-0029/iio:device*/in_intensity_ir_raw; do [ -r "$f" ] && LUX=$(cat "$f"); done
    v() { for f in "${TPWA_RUN:-/tmp}/$1" "/var/volatile/tmp/$1"; do [ -s "$f" ] && { tr -cd '0-9' < "$f"; return; }; done; }
    TV=$(v tvoc); EC=$(v eco2)
    awk -v st="$(cat "$S/temp")" -v sh="$(cat "$S/humidity")" -v rt="$RT" -v tv="$TV" -v ec="$EC" -v lx="$LUX" 'function q(t){return 17.2693875*t/(237.7+t)} # BusyBox awk heeft vaak geen exp(): reeks (verschil is klein)
      BEGIN{st/=1000;sh/=1000;r=(rt==""?st:rt/100);x=q(st)-q(r);y=1;k=1;for(i=1;i<20;i++){k*=x/i;y+=k} h=sh*y;if(h>100)h=100
      printf "{\"ok\":true,\"temperature\":%.1f,\"humidity\":%.1f,\"tvoc\":%s,\"eco2\":%s,\"intensity\":%s}\n", r, h, (tv==""?"null":tv+0), (ec==""?"null":ec+0), (lx==""?"null":lx+0)}' ;;
  status) S=$(sh "$DIR/tailscale.sh" status 2>/dev/null); [ -n "$S" ] || S='{}'; echo "{\"ok\":true,\"ts\":$S}" ;;
  install) R=${TPWA_RUN:-/tmp}; [ -f $R/tpts.phase ] && grep -qE '^(controleren|downloaden|controleren-download|uitpakken|testen|starten)$' $R/tpts.phase && fail "installatie loopt al"; rm -f $R/tpts.error; echo controleren > $R/tpts.phase; bg install ;;
  up) bg up ;;
  serve) bg serve ;;
  relogin) bg relogin ;;
  remove) bg remove ;;
  *) fail "op niet toegestaan" ;;
esac
