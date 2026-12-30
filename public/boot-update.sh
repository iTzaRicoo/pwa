#!/bin/sh
# Draait bij elke opstart (inittab-regel tpwa, gezet door reinstall.sh): herstelt en start alles,
# wacht op internet en controleert op een update. Met auto:true in config.js wordt die ook geïnstalleerd.
DIR="$(cd "$(dirname "$0")" && pwd -P)"
LOG=/var/volatile/tmp/toon-pwa-update.log
sh "$DIR/reinstall.sh"
(
  sleep 60; i=0
  until curl -s -m 5 -o /dev/null https://api.github.com || curl -s -m 5 -o /dev/null --cacert "$DIR/cacert.pem" https://api.github.com; do
    i=$((i+1)); [ $i -ge 30 ] && { echo "$(date) geen internet, gestopt"; exit 0; }; sleep 10
  done
  if grep -q "auto: *true" "$DIR/config.js"; then sh "$DIR/update.sh" check; [ -f "$DIR/update.json" ] && sh "$DIR/update.sh"; else sh "$DIR/update.sh" check; fi
) >> "$LOG" 2>&1 &
