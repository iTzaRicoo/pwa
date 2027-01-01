#!/bin/bash
# boost.test.sh: gaat een Boost altijd terug, ook als de Toon even niet antwoordt of een stand vasthield? En de nachtelijke lekcontrole en de rookmelding.
cd "$(dirname "$0")/.."; W=$(mktemp -d); trap 'kill $P 2>/dev/null; rm -rf "${W:?}"' EXIT; G=0; F=0; t() { if [ "$2" = "$3" ]; then G=$((G+1)); echo "  ✓  $1"; else F=$((F+1)); echo "  ✗  $1"; echo "       kreeg: $2 | verwacht: $3"; fi; }
python3 -I - "$W" <<'P' & P=$!
import http.server, sys, os
W = sys.argv[1]
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        open(W + '/vragen', 'a').write(self.path + '\n'); stuk = os.path.exists(W + '/stuk')
        b = b'{"result":"error"}' if stuk else b'{"result":"ok","currentTemp":"1900","currentSetpoint":"2050","programState":"2","activeState":"1","burnerInfo":"0","errorFound":"255","otCommError":"0","currentModulationLevel":"0"}'
        self.send_response(200); self.send_header('Content-Length', str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_POST(self):
        n = int(self.headers.get('Content-Length') or 0); d = self.rfile.read(n); stuk = os.path.exists(W + '/geen-internet'); open(W + '/berichten', 'a').write(('MIS ' if stuk else 'OK ') + (self.headers.get('Title') or '') + '\n')
        self.send_response(503 if stuk else 200); self.send_header('Content-Length', '0'); self.end_headers()
http.server.ThreadingHTTPServer(('127.0.0.1', 8391), H).serve_forever()
P
sleep 1; U=http://127.0.0.1:8391; export TPWA_DATA=$W/data TPWA_RUN=$W/run TPWA_NOWATCH=1 TOON_URL=$U TOON_LOCAL=$U LOG=$W/log PERS=$W/pers SLEEP=0 MAXLOOPS=1; mkdir -p "$TPWA_DATA" "$TPWA_RUN"; DATA=$TPWA_DATA; . public/hw-common.sh
vraag() { : > "$W/vragen"; boost_terug "$U" "$@" && R=0 || R=1; echo "$R $(tail -n 1 "$W/vragen" | sed 's/.*action=//')"; }
t "programma liep: loopt weer" "$(vraag 1950 1 1)" "0 changeSchemeState&state=1&temperatureState=1"; t "tijdelijke stand: programma" "$(vraag 1950 2 0)" "0 changeSchemeState&state=1&temperatureState=0"; t "stand werd vastgehouden: weer vasthouden" "$(vraag 1600 8 3)" "0 changeSchemeState&state=8&temperatureState=3"
t "programma stond uit: de temperatuur van toen" "$(vraag 1850 0 -1)" "0 setSetpoint&Setpoint=1850"; t "vasthouden zonder stand: de temperatuur" "$(vraag 1700 8 -1)" "0 setSetpoint&Setpoint=1700"; t "geen stand bekend: Thuis" "$(vraag 1950 1 -1)" "0 changeSchemeState&state=1&temperatureState=1"
touch "$W/stuk"; t "de Toon weigert: dat merken we" "$(vraag 1950 1 1 | cut -c1)" 1; rm -f "$W/stuk"
M() { rm -f "$W/run/tpm.pid"; sh public/toon-monitor.sh > /dev/null 2>&1; }
echo "$(( $(date +%s) - 10 )) 2050 100 1950 8 3" > "$DATA/boost"; : > "$W/vragen"; M; t "bewaking: afgelopen Boost teruggezet" "$(grep -c 'state=8&temperatureState=3' "$W/vragen") $([ -f "$DATA/boost" ] && echo nog || echo weg)" "1 weg"
echo "$(( $(date +%s) + 900 )) 2050 100 1950 1 1" > "$DATA/boost"; : > "$W/vragen"; M; t "lopende Boost blijft" "$(grep -c changeSchemeState "$W/vragen") $([ -f "$DATA/boost" ] && echo nog || echo weg)" "0 nog"
echo "$(( $(date +%s) - 10 )) 2200 100 1950 1 1" > "$DATA/boost"; : > "$W/vragen"; M; t "zelf een andere temperatuur gekozen: afblijven" "$(grep -c changeSchemeState "$W/vragen") $([ -f "$DATA/boost" ] && echo nog || echo weg)" "0 weg"
# rookalarm terwijl internet weg is: blijven proberen tot het aankomt, daarna niet nog eens
printf 'NTFY_URL="%s/rook"\n' "$U" > "$DATA/notify.conf"; mkdir -p "$TPWA_RUN/tpm"; cat > "$W/rook.sh" <<'R'
DIR=$1; DATA=$TPWA_DATA; ST=$TPWA_RUN/tpm; eval "$(sed -n '/^fld()/p; /^on()/p; /^chg()/p; /^cool()/p; /^send() {/,/^}/p; /^zwave() {/,/^}/p; /^loadconf() {/,/^}/p' "$DIR/toon-monitor.sh")"; . "$DIR/hw-common.sh"; loadconf; sleep() { :; }
curl() { case "$*" in *getDevices*) echo '{"dev_1":{"uuid":"r-1","name":"Gang","type":"FGSD002","AlarmStatus":"alarm","IsConnected":"1","CurrentBatteryLevel":"90","TamperingDetected":"0"}}' ;; *) command curl "$@" ;; esac; }
zwave
R
touch "$W/geen-internet"; : > "$W/berichten"; bash "$W/rook.sh" public; bash "$W/rook.sh" public; A=$(grep -c "^OK" "$W/berichten"); rm -f "$W/geen-internet"; bash "$W/rook.sh" public; B=$(grep -c "^OK ROOKMELDER" "$W/berichten"); bash "$W/rook.sh" public; t "rookalarm komt aan zodra internet er weer is, precies een keer" "$A $B $(grep -c "^OK ROOKMELDER" "$W/berichten")" "0 1 1"
t "temperatuur onder nul leesbaar" "$(eval "$(grep '^fmt()' public/toon-monitor.sh)"; echo "$(fmt -50) $(fmt 1940) $(fmt 800)")" "-0,5 19,4 8,0"
echo; echo "$G geslaagd, $F mislukt"; [ $F = 0 ]
