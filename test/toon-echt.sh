#!/bin/bash
# Test de scripts uit public/ op een ECHTE Toon, met de BusyBox van die Toon, vóórdat je ze installeert.
# Kopieert public/ naar een tijdelijke map op de Toon (/tmp/tpwa-echt-…), draait daar 'selftest.sh offline'
# (bestanden, sh -n van elk script, benodigde programma's, rekenfuncties van cgi-common en de stooklijn)
# en haalt de map daarna weer weg. Verandert niets aan de geïnstalleerde app of aan de Toon.
#   TOON=192.168.1.10 bash test/toon-echt.sh          (vraagt het root-wachtwoord van de Toon)
# Daarna, als de app al geïnstalleerd is, ook de zelftest van de geïnstalleerde versie:
#   TOON=192.168.1.10 GEINSTALLEERD=1 bash test/toon-echt.sh
set -u
cd "$(dirname "$0")/.."
TOON=${TOON:?zet TOON=<ip-adres van de Toon>}
# Dropbear op de Toon (2014) kent alleen ssh-rsa als sleutel
SSH="ssh -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa -o ConnectTimeout=15 root@$TOON"
T=/tmp/tpwa-echt-$$
echo "Nieuwe scripts testen op de Toon ($TOON), in $T"
tar cf - -C public --exclude=bin --exclude=toon-app --exclude='*.png' --exclude='*.woff2' . |
  $SSH "rm -rf $T; mkdir -p $T/data $T/run && tar xf - -C $T && cd $T && TPWA_DATA=$T/data TPWA_RUN=$T/run sh selftest.sh offline; rc=\$?; rm -rf $T; exit \$rc"
RC=$?
if [ "${GEINSTALLEERD:-0}" = 1 ]; then
  echo; echo "Zelftest van de geïnstalleerde app op de Toon"
  $SSH "sh /mnt/data/toon-pwa/app/selftest.sh"; R2=$?; [ $R2 -ge 2 ] && RC=2
fi
exit $RC
