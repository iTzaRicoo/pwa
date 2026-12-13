#!/bin/sh
# Eenmalig uitvoeren op de Toon: sh install-boot.sh   (verwijderen: sh install-boot.sh remove)
DIR="$(cd "$(dirname "$0")" && pwd)"
ROW="tpwa:345:once:/bin/sh $DIR/boot-update.sh"
sed -i '/^tpwa:/d' /etc/inittab
if [ "$1" = "remove" ]; then echo "boot-controle verwijderd"; exit 0; fi
[ -n "$(tail -c1 /etc/inittab)" ] && echo >> /etc/inittab
echo "$ROW" >> /etc/inittab
echo "boot-controle geïnstalleerd; actief vanaf de volgende opstart"
