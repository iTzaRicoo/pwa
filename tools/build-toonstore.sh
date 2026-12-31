#!/bin/bash
# Maakt van public/ het pakket voor de ToonStore (repository ToonSoftwareCollective/toonopafstand).
#   bash tools/build-toonstore.sh [uitvoermap]     (standaard: dist)
# Resultaat: <uitvoer>/toonopafstand/ = inhoud van die repository; <uitvoer>/catalogus/ = wat in de
# ToonStore-lijst (toonstore_AppRepository) hoort. De tag moet gelijk zijn aan version.txt, zonder v:
# het tsc-script op de Toon downloadt precies die tag. Release-bestanden gebruikt het niet, dus alles
# (ook bin/tpwa-httpd-armv5 en -armv7) moet in de commit zitten.
set -eu
cd "$(dirname "$0")/.."; ROOT=$PWD; OUT=${1:-$ROOT/dist}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
VER=$(sed 's/^v//' public/version.txt | tr -d ' \r\n'); echo "$VER" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "version.txt klopt niet: $VER"; exit 1; }
P=$OUT/toonopafstand; K=$OUT/catalogus; rm -rf "${OUT:?}/toonopafstand" "${OUT:?}/catalogus"; mkdir -p "$P/description" "$P/app" "$K"
# tegel op het hoofdniveau, volledige app in app/
cp -r public/toon-app/. "$P/"; cp -r public/. "$P/app/"; echo "$VER" > "$P/version.txt"
rm -f "$P/install.sh" "$P/app/cgi-bin" "$P/app/tpwa.token" "$P/app/climate.log" "$P/app/update.json" "$P/app/notify.conf"
cp "$P/app/install.sh" "$P/install.sh"; cp public/cacert.pem "$P/cacert.pem"
# updates lopen via de ToonStore, niet via een eigen GitHub-release
sed "s#repo:'[^']*'#repo:'',bron:'toonstore'#; s#auto:true#auto:false#" public/config.js > "$P/app/config.js"
mkdir -p "$P/broncode/tpwa-httpd"; cp tools/tpwa-httpd/tpwa-httpd.c tools/tpwa-httpd/maak.sh "$P/broncode/tpwa-httpd/"
cp tools/toonstore/README.md "$P/README.md"; cp tools/toonstore/THIRD-PARTY.md "$P/"; cp tools/toonstore/Changelog.txt "$P/Changelog.txt"
printf 'bin/* binary\n*.png binary\n*.ttf binary\n*.sh text eol=lf\n*.qml text eol=lf\n' > "$P/.gitattributes"; sed -i 's#^bin/#app/bin/#' "$P/.gitattributes"
DESC=$(cat tools/toonstore/omschrijving.txt); echo "$DESC" > "$P/description/description.txt"
N=$(ls tools/toonstore/toonopafstand_screenshot_*.png | wc -l); cp tools/toonstore/toonopafstand_screenshot_*.png "$K/"
cat > "$K/ToonRepo-entry.xml" <<X
	<app>
		<name>Toon op Afstand</name>
		<version>$VER</version>
		<folder>toonopafstand</folder>
		<description>$DESC</description>
		<author>Rico (iTzaRicoo)</author>
		<skipautoupdate>no</skipautoupdate>
		<screenshots>$N</screenshots>
		<firmwareminimum>5.0.00</firmwareminimum>
		<firmwaremaximum>9.99.9</firmwaremaximum>
		<toon2only>yes</toon2only>
		<allowdeletion>yes</allowdeletion>
	</app>
X
cp "$K/ToonRepo-entry.xml" "$P/"
# ---- controles ----
E=0; bad() { echo "FOUT: $*"; E=1; }
head -n 1 "$P/Changelog.txt" | grep -qx "$VER" || bad "Changelog.txt begint niet met $VER"
[ "$(cat "$P/version.txt")" = "$(sed 's/^v//' "$P/app/version.txt")" ] || bad "versies verschillen"
(cd "$P/app/bin" && sha256sum -c --quiet tpwa-httpd.sha256) || bad "bin/tpwa-httpd"
for f in ToonopafstandApp.qml qmldir toonopafstand.sh app/install.sh app/reinstall.sh app/uninstall.sh app/index.html; do [ -f "$P/$f" ] || bad "$f ontbreekt"; done
for f in $(find "$P" -name '*.sh'); do sh -n "$f" || bad "$f"; ! grep -q $'\r' "$f" || bad "$f heeft Windows-regeleinden"; done
! grep -rIlE 'ntfy\.sh/toon-[0-9a-f]{8}|tskey-|192\.168\.[0-9]+\.[0-9]+.{0,3}(token|tok=)' "$P" --include='*' | grep -v '/index.html$' | grep . || bad "mogelijk geheim in het pakket"
[ -z "$(find "$P" -name 'token' -o -name 'tpwa.token' -o -name '*.conf' -o -name '*.log')" ] || bad "instellingen of logs in het pakket"
python3 - "$K/ToonRepo-entry.xml" <<'Y' || bad "ToonRepo-entry.xml"
import sys,xml.dom.minidom as m;m.parse(sys.argv[1])
Y
[ $E = 0 ] || exit 1
echo "ToonStore-pakket $VER klaar: $P ($(du -sm "$P" | cut -f1) MB), catalogus: $K"
