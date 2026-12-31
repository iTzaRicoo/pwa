#!/bin/bash
# httpd.test.sh: het webservertje (tools/tpwa-httpd) onder geheugencontrole, ook met kwade invoer. Gebruik: bash test/httpd.test.sh
cd "$(dirname "$0")/.."; W=$(mktemp -d); P=9017; U=http://127.0.0.1:$P/cgi-bin; G=0; F=0; trap 'kill $PID 2>/dev/null; rm -rf "${W:?}"' EXIT
t() { if [ "$2" = "$3" ]; then G=$((G+1)); echo "  ✓  $1"; else F=$((F+1)); echo "  ✗  $1"; echo "       kreeg: $2 | verwacht: $3"; fi; }
gcc -O1 -g -w -fsanitize=address,undefined -o $W/h tools/tpwa-httpd/tpwa-httpd.c || exit 1; mkdir -p $W/r/cgi-bin; s() { printf '#!/bin/sh\n%s\n' "$2" > $W/r/cgi-bin/$1; }
s hoi 'echo "Content-Type: text/plain"; echo; echo "$QUERY_STRING|$HTTP_X_A|$REMOTE_ADDR|$HTTP_PROXY"'; s traag 'sleep 1; echo "Status: 418 Thee"; echo; echo x'; s groot 'echo; dd if=/dev/zero bs=1000 count=3000 2>/dev/null'; s los '(sleep 30 &); echo; echo los'; s leeg 'exit 3'; s stukjes 'printf "Content-"; sleep 1; printf "Type: a/b\n"; sleep 1; printf "\nab"; sleep 1; printf cd'
$W/h -p $P -h $W/r 2>$W/log & PID=$!; sleep 1; c() { curl -s -m 20 "$@"; }; k() { c -o /dev/null -w '%{http_code}' "$@"; }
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
echo; echo "$G geslaagd, $F mislukt"; [ $F = 0 ]
