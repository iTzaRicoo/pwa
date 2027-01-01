#!/bin/sh
# Start de kleine webservice op poort 8099 (busybox httpd) met alleen de CGI's van de app:
#   cgi-bin/update  update starten       cgi-bin/bxt  BoxTalk-instellingen en Boost
#   cgi-bin/ts      Tailscale en Toon-info      cgi-bin/app  ToonStore, meldingen, logboek
#   cgi-bin/hw      HomeWizard                  cgi-bin/slim uurprijzen en slim schakelen
#   cgi-bin/klimaat stooklijn en slim voorverwarmen     cgi-bin/gezin rechten voor gezinsleden
#   cgi-bin/push    meldingen van de app zelf          cgi-bin/thuis wie is er thuis
#   cgi-bin/waak    kosten uitgelegd en ketelwacht     cgi-bin/vakantie warm terug en vakantiewacht
# De webroot op 8099 bevat alleen cgi-bin, niet de app-map (daar staan notify.conf en logs niet meer
# open). Elke CGI vraagt het token uit /mnt/data/toon-pwa/token.
DIR="$(cd "$(dirname "$0")" && pwd -P)"
DATA=${TPWA_DATA:-/mnt/data/toon-pwa}; WWW=$DATA/www8099
PORT=$(sed -n 's/.*updPort: *\([0-9]*\).*/\1/p' "$DIR/config.js"); PORT=${PORT:-8099}
L=${TPWA_RUN:-/tmp}/toon-pwa-server.log
# webserver kiezen: BusyBox httpd als die er is; anders tpwa-httpd (klein eigen programma uit bin/, alleen
# CGI). Nodig op o.a. Toon 2 met BusyBox 1.27.2, die geen httpd heeft (en lighttpd heeft geen mod_cgi).
SRV=""
if [ -n "${TPWA_HTTPD:-}" ]; then SRV=$TPWA_HTTPD
elif busybox --list 2>/dev/null | grep -qx httpd; then SRV=busybox
else
  # Toon 2: ARMv7 met hard-float glibc; Toon 1: ARMv5
  case "$(uname -m)" in arm*|aarch64) if [ -e /lib/ld-linux-armhf.so.3 ]; then B="$DIR/bin/tpwa-httpd-armv7"; else B="$DIR/bin/tpwa-httpd-armv5"; fi ;; *) B="" ;; esac
  if [ -n "$B" ] && [ -f "$B" ] && (cd "$DIR/bin" && sha256sum -c tpwa-httpd.sha256 >/dev/null 2>&1); then
    mkdir -p "$DATA/bin"; cmp -s "$B" "$DATA/bin/tpwa-httpd" || { cp "$B" "$DATA/bin/tpwa-httpd.t" && mv "$DATA/bin/tpwa-httpd.t" "$DATA/bin/tpwa-httpd"; }
    chmod 755 "$DATA/bin/tpwa-httpd"; SRV="$DATA/bin/tpwa-httpd"
  fi
fi
[ -n "$SRV" ] || { echo "$(date) geen webserver: busybox heeft geen httpd en bin/tpwa-httpd-armv5/7 ontbreekt of is beschadigd" | tee -a "$L"; exit 1; }
rm -rf "$DIR/cgi-bin"   # oude CGI-map van v3.0/v3.1 (zonder token)
mkdir -p "$WWW/cgi-bin"
# token: eenmalig aanmaken; de app leest het via tpwa.token (alleen dezelfde website kan dat lezen)
# token: 32 hex-tekens uit /dev/urandom. Alleen met dd en md5sum: BusyBox 1.27.2 van de Toon 2 kent
# 'od -N' en 'head -c' niet (gaf een leeg token, of het md5 van niets). Zo'n token wordt vervangen.
okt() { grep -qE '^[0-9a-f]{32}$' "$1" 2>/dev/null && ! grep -q d41d8cd98f00b204e9800998ecf8427e "$1"; }
okt "$DATA/token" || { dd if=/dev/urandom bs=32 count=1 2>/dev/null | md5sum | cut -c1-32 > "$DATA/token.t" && okt "$DATA/token.t" && mv "$DATA/token.t" "$DATA/token"; chmod 600 "$DATA/token"; }
grep -qE '^[0-9a-f]{32}$' "$DATA/token" 2>/dev/null || { echo "$(date) kon geen token maken" | tee -a "${TPWA_RUN:-/tmp}/toon-pwa-server.log"; exit 1; }
cp "$DATA/token" "$DIR/tpwa.token"; chmod 644 "$DIR/tpwa.token"
# notify.conf hoort niet in een map die de webserver deelt
[ -f "$DIR/notify.conf" ] && [ ! -f "$DATA/notify.conf" ] && mv "$DIR/notify.conf" "$DATA/notify.conf"
cat > "$WWW/cgi-bin/update" <<'CGI'
#!/bin/sh
DIR=__DIR__
. "$DIR/cgi-common.sh"
echo "Content-Type: text/plain"; echo "Access-Control-Allow-Origin: *"; echo
T=$(cat "$DATA/token" 2>/dev/null); [ -n "$T" ] && [ "$(arg tok)" = "$T" ] || { echo denied; exit 0; }
wie; [ "$ROL" = beheer ] || { echo denied; exit 0; }
L=/tmp/tpu.lock
if [ -f $L ] && [ $(( $(date +%s) - $(cat $L) )) -lt 120 ]; then echo busy; exit 0; fi
date +%s > $L
( sh "$DIR/update.sh" >> /var/volatile/tmp/toon-pwa-update.log 2>&1 </dev/null & )
echo started
CGI
for n in bxt ts app hw slim klimaat gezin push thuis waak vakantie; do cp "$DIR/cgi-$n.sh" "$WWW/cgi-bin/$n"; done
for n in update bxt ts app hw slim klimaat gezin push thuis waak vakantie; do sed -i "s#__DIR__#$DIR#" "$WWW/cgi-bin/$n"; done
chmod +x "$WWW/cgi-bin/"*
# Tailscale serve kan /cgi-bin/x doorgeven als /cgi-bin/x of als /cgi-bin/cgi-bin/x; beide werken zo
ln -sfn . "$WWW/cgi-bin/cgi-bin"
# een oude instantie op deze poort eerst stoppen
# processen zoeken via /proc: 'ps' op de Toon (procps) toont zonder opties alleen de eigen terminal en geen argumenten
pids() { for d in /proc/[0-9]*; do [ "${d#/proc/}" = "$$" ] && continue; c=$(tr '\000' ' ' < "$d/cmdline" 2>/dev/null); case "$c" in *"$1"*) echo "${d#/proc/}" ;; esac; done; }
OLDP=$(pids "httpd -p $PORT ")
for p in $OLDP; do kill "$p" 2>/dev/null; done
# wachten tot de poort echt vrij is (anders kan de nieuwe server niet starten)
for i in 1 2 3 4 5 6 7 8 9 10; do A=0; for p in $OLDP; do kill -0 "$p" 2>/dev/null && A=1; done; [ $A = 0 ] && break; sleep 0.5 2>/dev/null || sleep 1; done
# firewall: sommige Toons laten alleen poort 22 en 80 door. Poort 8099 alleen openzetten voor het
# thuisnetwerk (privé-adressen); via Tailscale komt het verkeer via 127.0.0.1 en is dit niet nodig.
IPT=/usr/sbin/iptables; [ -x $IPT ] || IPT=$(which iptables 2>/dev/null)
if [ -z "${TPWA_DATA:-}" ] && [ -n "$IPT" ]; then
  for n in 192.168.0.0/16 10.0.0.0/8 172.16.0.0/12; do
    $IPT -L INPUT -n 2>/dev/null | grep -q "ACCEPT.*${n%/*}.*dpt:$PORT" || $IPT -I INPUT -p tcp -s $n --dport $PORT -j ACCEPT 2>/dev/null
  done
fi
if [ "$SRV" = busybox ]; then
  busybox httpd -p "$PORT" -h "$WWW" || { echo "$(date) busybox httpd start niet op poort $PORT (poort bezet?)" | tee -a "$L"; exit 1; }   # toon-lint: ok alleen als busybox --list httpd noemt
else
  ( "$SRV" -p "$PORT" -h "$WWW" >> "$L" 2>&1 </dev/null & )
fi
for i in 1 2 3 4 5; do sleep 1; curl -s -m 3 "http://127.0.0.1:$PORT/cgi-bin/ts?op=ping" | grep -q '"ok"' && break; done
if curl -s -m 5 "http://127.0.0.1:$PORT/cgi-bin/ts?op=ping" | grep -q '"ok"'; then echo "$(date) app-diensten op poort $PORT werken ($SRV)" | tee -a "$L"
else echo "$(date) app-diensten op poort $PORT gestart, maar geven geen antwoord" | tee -a "$L"; fi
# poortwachter: alleen als er rechten voor gezinsleden zijn (Menu > Gezinsleden). Alles van buiten gaat dan via 127.0.0.1:8098
sh "$DIR/poortwachter.sh" start >> "$L" 2>&1
# Tailscale na een herstart: init start tailscaled (inittab); 'serve' blijft bewaard in de status
