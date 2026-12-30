#!/bin/sh
# Oude naam; doet nu hetzelfde als reinstall.sh (alles herstellen en starten).
#   sh install-boot.sh remove   -> opstartregels weghalen
DIR="$(cd "$(dirname "$0")" && pwd -P)"
if [ "$1" = remove ]; then sed -i '/^tpwa:/d;/^tpts:/d' /etc/inittab; init q 2>/dev/null; echo "opstartregels verwijderd"; exit 0; fi
sh "$DIR/reinstall.sh" && echo "klaar"
