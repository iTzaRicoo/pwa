#!/bin/sh
# Draait bij elke opstart op de achtergrond: wacht op internet en controleert op een update.
# Met auto:true in config.js wordt de update ook meteen geïnstalleerd.
DIR="$(cd "$(dirname "$0")" && pwd)"
sh "$DIR/update-server.sh" >> /var/volatile/tmp/toon-pwa-update.log 2>&1
LOG=/var/volatile/tmp/toon-pwa-update.log
(
  sleep 60; i=0
  until curl -Nks -m 5 -o /dev/null https://api.github.com; do
    i=$((i+1)); [ $i -ge 30 ] && { echo "$(date) geen internet, gestopt"; exit 0; }; sleep 10
  done
  if grep -q "auto: *true" "$DIR/config.js"; then sh "$DIR/update.sh"; else sh "$DIR/update.sh" check; fi
) >> "$LOG" 2>&1 &
