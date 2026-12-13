#!/bin/sh
# Gebruik: sh update.sh          -> installeert de laatste GitHub-release
#          sh update.sh check    -> controleert alleen en schrijft update.json
if [ "$1" != "--run" ]; then DIR="$(cd "$(dirname "$0")" && pwd)"; cp "$0" /tmp/tpu.sh; exec sh /tmp/tpu.sh --run "$DIR" "$1"; fi
DIR="$2"; MODE="$3"
REPO=$(sed -n "s/.*repo: *'\([^']*\)'.*/\1/p" "$DIR/config.js")
{ [ -z "$REPO" ] || [ "$REPO" = "GEBRUIKER/REPO" ]; } && { echo "$(date) repo ontbreekt in config.js"; exit 1; }
T=/tmp/toon-pwa-update; rm -rf $T; mkdir -p $T
curl -NLks -m 30 "https://api.github.com/repos/$REPO/releases/latest" -o $T/rel.json
TAG=$(grep '"tag_name"' $T/rel.json | head -n1 | sed 's/.*: *"\(.*\)".*/\1/')
TAR=$(grep '"tarball_url"' $T/rel.json | head -n1 | sed 's/.*: *"\(.*\)".*/\1/')
URL=$(grep '"html_url"' $T/rel.json | head -n1 | sed 's/.*: *"\(.*\)".*/\1/')
[ -z "$TAG" ] && { echo "$(date) geen release gevonden voor $REPO"; exit 1; }
n() { echo "$1" | sed 's/^[vV]//'; }
if [ "$MODE" = "check" ]; then
  if [ "$(n "$TAG")" != "$(n "$(cat "$DIR/version.txt")")" ]; then
    echo "{\"tag\":\"$TAG\",\"url\":\"$URL\"}" > "$DIR/update.json"; echo "$(date) update beschikbaar: $TAG"
  else rm -f "$DIR/update.json"; echo "$(date) up-to-date ($TAG)"; fi
  rm -rf $T; exit 0
fi
curl -NLks -m 120 "$TAR" -o $T/a.tgz && (cd $T && tar zxf a.tgz) || { echo "$(date) download mislukt"; exit 1; }
SRC=$(find $T -maxdepth 2 -type d -name public | head -n1)
[ -f "$SRC/index.html" ] || { echo "$(date) public/index.html ontbreekt in release"; exit 1; }
cp "$DIR/config.js" $T/config.keep
cp -r "$SRC"/. "$DIR"/
cp $T/config.keep "$DIR/config.js"
echo "$TAG" > "$DIR/version.txt"; rm -f "$DIR/update.json"; rm -rf $T
echo "$(date) bijgewerkt naar $TAG"
