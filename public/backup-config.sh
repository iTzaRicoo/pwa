#!/bin/sh
# Back-up van de Toon-configuratie met roterende kopieën.
# Gebruik: sh backup-config.sh            -> back-up maken (alleen als er iets veranderd is)
#          sh backup-config.sh list       -> back-ups tonen
#          sh backup-config.sh restore NAAM  -> teruggezet (NIET getest; daarna de Toon herstarten)
F=${F:-/mnt/data/qmf/config/config_happ_thermstat.xml}; D=${D:-/mnt/data/toon-pwa-backups}; KEEP=${KEEP:-14}
mkdir -p "$D"
case "$1" in
 list) ls -1 "$D" ;;
 restore)
  [ -f "$D/$2" ] || { echo "Kies een naam uit: sh backup-config.sh list"; exit 1; }
  cp "$F" "$D/vooraf-herstel-$(date +%Y%m%d-%H%M%S).xml" && cp "$D/$2" "$F" && echo "Teruggezet. Start de Toon opnieuw op zodat hij de configuratie inleest." ;;
 *)
  last=$(ls -1t "$D"/config-*.xml 2>/dev/null | head -n1)
  if [ -n "$last" ] && cmp -s "$F" "$last"; then echo "geen wijziging"; exit 0; fi
  cp "$F" "$D/config-$(date +%Y%m%d-%H%M%S).xml" && echo "back-up gemaakt"
  ls -1t "$D"/config-*.xml | tail -n +$((KEEP+1)) | while read x; do rm -f "$x"; done ;;
esac
