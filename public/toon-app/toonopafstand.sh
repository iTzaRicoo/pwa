#!/bin/sh
# Gestart door het tsc-script van de ToonStore (als root) zodra de tegel 'Op afstand' laadt:
# de Toon-app schrijft "external-toonopafstand" in /tmp/tsc.command.
# - pakket uit de ToonStore: de volledige app zit in de map app/; die wordt geïnstalleerd als hij nieuwer is;
# - staat de app er al: alles herstellen (bijv. na een firmware-update);
# - anders: de app van GitHub installeren.
D="$(cd "$(dirname "$0")" && pwd -P)"
DATA=${TPWA_DATA:-/mnt/data/toon-pwa}; A=$DATA/app; R=${TPWA_RUN:-/tmp}; L=$R/toon-pwa-install.log
# het scherm kan kort na elkaar herstarten: nooit twee installaties tegelijk
K=$R/tpwa-tegel.lock
if ! mkdir "$K" 2>/dev/null; then T=$(cat "$K/t" 2>/dev/null); [ $(( $(date +%s) - ${T:-0} )) -lt 600 ] && exit 0; fi
date +%s > "$K/t"; trap 'rm -f "$K/t"; rmdir "$K" 2>/dev/null' EXIT
v() { sed 's/[^0-9.]//g' "$1" 2>/dev/null | head -n 1; }
nieuwer() { awk -v a="$1" -v b="$2" 'BEGIN{n=split(a,x,".");m=split(b,y,".");if(m>n)n=m;for(i=1;i<=n;i++){if(x[i]+0>y[i]+0)exit 0;if(x[i]+0<y[i]+0)exit 1}exit 1}'; }
if [ -f "$D/app/index.html" ] && [ -f "$D/app/install.sh" ]; then
  mkdir -p "$DATA"; v "$D/version.txt" > "$DATA/toonstore"   # onthoudt dat de ToonStore de tegel beheert
  if [ ! -f "$A/index.html" ] || nieuwer "$(v "$D/app/version.txt")" "$(v "$A/version.txt")"; then
    sh "$D/app/install.sh" "$D/app" >> "$L" 2>&1
    [ "$(v "$A/version.txt")" = "$(v "$D/app/version.txt")" ] || { echo "$(date '+%F %T') installeren uit de ToonStore mislukt; volgende keer opnieuw" >> "$L"; exit 1; }
  else sh "$A/reinstall.sh"; fi
  rm -rf "${D:?}/app"   # staat nu in /mnt/data; dit scheelt ruim 6 MB op de systeemschijf
elif [ -f "$A/reinstall.sh" ]; then sh "$A/reinstall.sh"
else cd /tmp && sh "$D/install.sh" >> "$L" 2>&1; fi
