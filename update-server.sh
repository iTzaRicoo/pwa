#!/bin/sh
# Start een minimale webservice (busybox httpd, poort 8099) waarmee de PWA een update kan starten.
DIR="$(cd "$(dirname "$0")" && pwd)"
PORT=$(sed -n 's/.*updPort: *\([0-9]*\).*/\1/p' "$DIR/config.js"); PORT=${PORT:-8099}
busybox --list 2>/dev/null | grep -qx httpd || { echo "$(date) busybox httpd ontbreekt, geen update-knop mogelijk"; exit 1; }
mkdir -p "$DIR/cgi-bin"
cat > "$DIR/cgi-bin/update" <<'CGI'
#!/bin/sh
echo "Content-Type: text/plain"; echo
L=/tmp/tpu.lock
if [ -f $L ] && [ $(( $(date +%s) - $(cat $L) )) -lt 120 ]; then echo busy; exit 0; fi
date +%s > $L
( sh "__DIR__/update.sh" >> /var/volatile/tmp/toon-pwa-update.log 2>&1 </dev/null & )
echo started
CGI
sed -i "s#__DIR__#$DIR#" "$DIR/cgi-bin/update"; chmod +x "$DIR/cgi-bin/update"
busybox httpd -p "$PORT" -h "$DIR" && echo "$(date) update-service op poort $PORT"
