#!/bin/bash
# httpd.test.sh: het webservertje (tools/tpwa-httpd) onder geheugencontrole, ook met kwade invoer. Gebruik: bash test/httpd.test.sh
cd "$(dirname "$0")/.."; W=$(mktemp -d); P=9017; U=http://127.0.0.1:$P/cgi-bin; G=0; F=0; trap 'kill $PID 2>/dev/null; rm -rf "${W:?}"' EXIT
t() { if [ "$2" = "$3" ]; then G=$((G+1)); echo "  ✓  $1"; else F=$((F+1)); echo "  ✗  $1"; echo "       kreeg: $2 | verwacht: $3"; fi; }
Z=; setarch -R true 2>/dev/null && Z="setarch -R"      # geheugencontrole en willekeurige adressen bijten elkaar op nieuwe kernels: dan start het programma soms niet
gcc -O1 -g -w -fsanitize=address,undefined -o $W/h tools/tpwa-httpd/tpwa-httpd.c || exit 1; mkdir -p $W/r/cgi-bin; s() { printf '#!/bin/sh\n%s\n' "$2" > $W/r/cgi-bin/$1; }
s hoi 'echo "Content-Type: text/plain"; echo; echo "$QUERY_STRING|$HTTP_X_A|$REMOTE_ADDR|$HTTP_PROXY"'; s traag 'sleep 1; echo "Status: 418 Thee"; echo; echo x'; s groot 'echo; dd if=/dev/zero bs=1000 count=3000 2>/dev/null'; s los '(sleep 30 &); echo; echo los'; s leeg 'exit 3'; s stukjes 'printf "Content-"; sleep 1; printf "Type: a/b\n"; sleep 1; printf "\nab"; sleep 1; printf cd'
$Z $W/h -p $P -h $W/r 2>$W/log & PID=$!; sleep 1; c() { curl -s -m 20 "$@"; }; k() { c -o /dev/null -w '%{http_code}' "$@"; }
t "vraag, kopregel en adres" "$(c -H 'X-A: b' -H 'Proxy: kwaad' "$U/hoi?a=1&b=%20")" "a=1&b=%20|b|127.0.0.1|"; t "dubbel pad (Tailscale serve)" "$(c "$U/cgi-bin/hoi?z")" "z||127.0.0.1|"; t "Status van het script" "$(k $U/traag)" 418
t "geen paden, geen hoofdletters, geen bestanden" "$(k --path-as-is $U/../etc)$(k $U/HOI)$(k $U/hoi/x)$(k http://127.0.0.1:$P/)$(k $U/bestaatniet)$(k "$U/..%2fhoi")" 404404404404404404; t "alleen GET en HEAD" "$(k -X POST $U/hoi)$(k -X DELETE $U/hoi)" 405405; t "HEAD zonder inhoud" "$(c -I $U/hoi | tail -c 4 | od -An -tx1 | tr -d ' ')" 0d0a0d0a
t "script zonder antwoord" "$(k $U/leeg)" 500; t "groot antwoord" "$(c $U/groot | wc -c)" 3000000; t "in stukjes" "$(c $U/stukjes)" abcd; b=$(date +%s); t "achtergebleven proces houdt niets op" "$(c $U/los)" los; [ $(( $(date +%s) - b )) -lt 5 ]; t "en dat gaat vlot" $? 0
t "twaalf tegelijk" "$(for i in 1 2 3 4 5 6 7 8 9 10 11 12; do k $U/traag & done; wait $(jobs -p | grep -vx $PID))" "$(printf '418%.0s' 1 2 3 4 5 6 7 8 9 10 11 12)"
python3 - $P <<'Y'
import socket,os,sys,random
random.seed(4); L=[b"",b"GET",b"GET / HTTP/9\r\n\r\n",b"A"*40000,b"GET /cgi-bin/hoi HTTP/1.1\r\n"+b"X: y\r\n"*900+b"\r\n",b"GET /cgi-bin/hoi\0x HTTP/1.1\r\n\r\n",b"\r\n\r\n",b"GET  HTTP/1.1\r\n\r\n",b"GET http://x HTTP/1.1\r\n\r\n",b"GET /cgi-bin/hoi?"+b"q"*16000+b" HTTP/1.1\r\n\r\n"]+[bytes(random.randrange(256) for _ in range(random.randrange(1,3000)))+b"\r\n\r\n" for _ in range(60)]
for d in L:
    s=socket.create_connection(("127.0.0.1",int(sys.argv[1])),5); s.settimeout(3)
    try: s.sendall(d); s.shutdown(1); s.recv(60)
    except OSError: pass
    s.close()
Y
t "leeft nog na 70 kwade verzoeken" "$(c "$U/hoi?na")" "na||127.0.0.1|"; t "geen geheugenfouten" "$(grep -cE 'ERROR|runtime error|overflow' $W/log)" 0

# ---- poortwachter: rechten voor gezinsleden ----
B=9018; Q=9019; cat > $W/toon.py <<'Y'
import http.server,sys
class H(http.server.BaseHTTPRequestHandler):
    def do(s):
        n=int(s.headers.get('Content-Length') or 0); b=s.rfile.read(n).decode(); o=(s.command+' '+s.path+' '+b+' '+str(s.headers.get('Tailscale-User-Login'))+' '+str(s.headers.get('X-Eigen'))).encode()
        if s.path=='/groot': o=b'z'*2000000
        s.send_response(200); s.send_header('Content-Length',str(len(o))); s.end_headers(); s.wfile.write(o if s.command!='HEAD' else b'')
    do_GET=do_POST=do_HEAD=do_PUT=do; log_message=lambda *a:None
http.server.ThreadingHTTPServer(('127.0.0.1',int(sys.argv[1])),H).serve_forever()
Y
python3 $W/toon.py $B & TP=$!; printf 'ouder@voorbeeld.nl,beheer,Ouder\nkind@voorbeeld.nl,bedienen,Kind\noma@voorbeeld.nl,kijken,Oma\nweg@voorbeeld.nl,geen,Weg\n*,kijken,\n' > $W/gezin.csv
s wie 'echo; echo "$TPWA_ROL|$TPWA_WIE"'; TPWA_ROL=beheer $Z $W/h -p $Q -h $W/r -a 127.0.0.1 -r $B -g $W/gezin.csv 2>$W/log2 & PW=$!; trap 'kill $PID $PW $TP 2>/dev/null; rm -rf "${W:?}"' EXIT; sleep 1
A=http://127.0.0.1:$Q; d() { wie=$1; shift; c -o /dev/null -w '%{http_code}' ${wie:+-H "Tailscale-User-Login: $wie"} --path-as-is "$@"; }; T=/happ_thermstat?action=; O=ouder@voorbeeld.nl K=kind@voorbeeld.nl M=oma@voorbeeld.nl
t "kijken: lezen mag, bedienen en instellen niet" "$(d $M "$A${T}getThermostatInfo")$(d $M "$A/hcb_rrd?action=getRrdData&loggerName=x")$(d $M "$A/pwa/index.html")$(d $M "$A${T}setSetpoint&Setpoint=2000")$(d $M "$A/hdrv_zwave?action=basicCommand&uuid=a&state=1")$(d $M "$A/hcb_config?action=setObjectConfig&config=x")" 200200200403403403
t "bedienen: temperatuur, stand en stekkers wel, instellen niet" "$(d $K "$A${T}setSetpoint&Setpoint=2000")$(d $K "$A${T}changeSchemeState&state=8&temperatureState=3")$(d $K "$A/hdrv_zwave?action=basicCommand&uuid=a&state=1")$(d $K "$A${T}updateStateValue&stateId=0&newValue=2500")$(d $K "$A${T}SetHoliday&x=1")$(d $K -d 'action=setObjectConfig&config=x' "$A/hcb_config")" 200200200403403403
t "beheer mag alles" "$(d $O "$A${T}updateStateValue&stateId=0")$(d $O -d 'action=setObjectConfig&config=x' "$A/hcb_config")$(d OUDER@voorbeeld.nl "$A${T}SetHoliday&x=1")" 200200200
t "geen toegang, onbekende en niemand" "$(d weg@voorbeeld.nl "$A${T}getThermostatInfo")$(d vreemd@x.nl "$A${T}getThermostatInfo")$(d vreemd@x.nl "$A${T}setSetpoint&Setpoint=1")$(d '' "$A${T}setSetpoint&Setpoint=1")" 403200403403
t "eromheen gaan lukt niet" "$(for x in "${T}getThermostatInfo&action=setSetpoint&Setpoint=1" "/happ_thermstat?%61ction=setSetpoint&action=getThermostatInfo" "//happ_thermstat?action=setSetpoint" "/./happ_thermstat?action=setSetpoint" "/x/../happ_thermstat?action=setSetpoint" "/%68app_thermstat?action=setSetpoint" "/HAPP_thermstat?action=setSetpoint" "${T}getThermostatInfo;action=setSetpoint" "${T}SetSetpoint" "/happ_thermstat/?action=setSetpoint" "/pwa/x?action=setSetpoint" "/happ_thermstat?Action=setSetpoint&action=getThermostatInfo"; do d $M "$A$x"; done; d $M --request-target "http://x/happ_thermstat?action=setSetpoint" $A/)" "$(printf '403%.0s' 1 2 3 4 5 6 7 8 9 10 11 12 13)"
t "een tweede naam meesturen wordt geweigerd" "$(d $M -H "Tailscale-User-Login: $O" "$A${T}setSetpoint")" 400
t "scripts horen wie het is, ook als de omgeving iets anders zegt" "$(c -H "Tailscale-User-Login: $M" $A/cgi-bin/wie) $(c $A/cgi-bin/wie) $(c -H "Tailscale-User-Login: $O" -H 'Tpwa-Rol: beheer' $A/cgi-bin/wie)" "kijken|$M kijken| beheer|$O"
t "POST komt heel aan, naam gaat niet mee naar de Toon" "$(c -H "Tailscale-User-Login: $O" -H 'X-Eigen: ja' -d "action=setObjectConfig&config=$(printf 'q%.0s' $(seq 3000))" $A/hcb_config | sed 's/q\{3000\}/Q/')" "POST /hcb_config action=setObjectConfig&config=Q None ja"
t "groot antwoord en HEAD" "$(c -H "Tailscale-User-Login: $O" $A/groot | wc -c) $(d $M -I $A/pwa/index.html)" "2000000 200"
rm $W/gezin.csv; t "zonder bestand: alleen kijken" "$(d $O "$A${T}setSetpoint")$(d $O "$A${T}getThermostatInfo")" 403200; kill $TP; sleep 0.3; t "Toon weg: nette fout" "$(d $O "$A${T}getThermostatInfo")" 502
$Z $W/h -p 9020 -h $W/r -r 80 2>/dev/null; t "start nooit open op het netwerk" $? 2; t "geen geheugenfouten in de poortwachter" "$(grep -cE 'ERROR|runtime error|overflow' $W/log2)" 0
echo; echo "$G geslaagd, $F mislukt"; [ $F = 0 ]
