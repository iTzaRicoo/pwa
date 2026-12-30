#!/bin/sh
# Gebruik: sh update.sh          -> installeert de laatste GitHub-release (via install.sh)
#          sh update.sh check    -> controleert alleen en schrijft update.json
DIR="$(cd "$(dirname "$0")" && pwd -P)"
REPO=$(sed -n "s/.*repo: *'\([^']*\)'.*/\1/p" "$DIR/config.js")
grep -q "bron: *'toonstore'" "$DIR/config.js" && [ -z "$REPO" ] && { rm -f "${DIR:?}/update.json"; echo "$(date) updates komen via de ToonStore"; exit 0; }
{ [ -z "$REPO" ] || [ "$REPO" = "GEBRUIKER/REPO" ]; } && { echo "$(date) repo ontbreekt in config.js"; exit 1; }
# nwr a b: is versie a nieuwer dan b? (v3.10.0 > v3.9.1; nooit "bijwerken" naar iets ouders)
nwr() { awk -v a="$(echo "$1" | sed 's/^[vV]//')" -v b="$(echo "$2" | sed 's/^[vV]//')" 'BEGIN{n=split(a,x,".");m=split(b,y,".");if(m>n)n=m;for(i=1;i<=n;i++){if(x[i]+0>y[i]+0)exit 0;if(x[i]+0<y[i]+0)exit 1}exit 1}'; }
if [ "$1" = check ]; then
  T=${TPWA_RUN:-/tmp}/toon-pwa-check; rm -rf $T; mkdir -p $T
  # TLS altijd controleren; bij een certificaatfout de meegeleverde bundel
  curl -fsSL -m 30 "https://api.github.com/repos/$REPO/releases/latest" -o $T/rel.json ||
    curl -fsSL -m 30 --cacert "$DIR/cacert.pem" "https://api.github.com/repos/$REPO/releases/latest" -o $T/rel.json ||
    { echo "$(date) GitHub niet bereikbaar of certificaat ongeldig"; rm -rf $T; exit 1; }
  TAG=$(grep '"tag_name"' $T/rel.json | head -n1 | sed 's/.*: *"\(.*\)".*/\1/')
  URL=$(grep '"html_url"' $T/rel.json | head -n1 | sed 's/.*: *"\(.*\)".*/\1/')
  if [ -n "$TAG" ] && nwr "$TAG" "$(cat "$DIR/version.txt")"; then
    echo "{\"tag\":\"$TAG\",\"url\":\"$URL\"}" > "$DIR/update.json"; echo "$(date) update beschikbaar: $TAG"
  else rm -f "$DIR/update.json"; echo "$(date) up-to-date ($TAG)"; fi
  rm -rf $T; exit 0
fi
# install.sh vervangt de hele app-map; daarom vanuit een kopie in /tmp draaien
cp "$DIR/install.sh" /tmp/tpwa-install.sh && cp "$DIR/cacert.pem" /tmp/tpwa-cacert.pem 2>/dev/null
cd /tmp && TPWA_REPO="$REPO" sh /tmp/tpwa-install.sh
