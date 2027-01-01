# Gedeeld door toon-monitor.sh en cgi-push.sh: meldingen van de app zelf (Web Push), zonder aparte app.
# De Toon versleutelt elke melding voor elke telefoon apart (tpwa-hulp). Google, Apple of Mozilla brengt hem
# naar de telefoon, maar kan hem niet lezen. Nodig: de app geopend via https (Buitenshuis).
#   $DATA/push.sleutel   de sleutel van deze Toon (32 bytes, alleen leesbaar voor root)
#   $DATA/push.csv       id,endpoint,p256dh,auth,naam,uit,wie,datum    (uit: soorten die deze telefoon niet wil, met spaties)
PUC=$DATA/push.csv; PUK=$DATA/push.sleutel; PUR=${TPWA_RUN:-/tmp}/tpwa-push
# alleen de echte bezorgdiensten van browsers; nooit een adres in huis of ergens anders
pu_ok() { echo "$1" | grep -qE '^https://(fcm\.googleapis\.com|android\.googleapis\.com|[a-z0-9.-]+\.push\.apple\.com|[a-z0-9.-]+\.push\.services\.mozilla\.com|[a-z0-9.-]+\.notify\.windows\.com)/[A-Za-z0-9_.:=~%/?&+-]{8,900}$' || { [ -n "$TPWA_PUSHTEST" ] && echo "$1" | grep -qE '^https?://127\.0\.0\.1[:/]'; }; }
pu_js() { printf '%s' "$1" | json; }
pu_weg() { [ -f "$PUC" ] && grep -v "^$1," "$PUC" > "$PUC.t"; mv "$PUC.t" "$PUC" 2>/dev/null; chmod 600 "$PUC" 2>/dev/null; return 0; }
# pu_een REGEL SOORT PRIORITEIT JSON: 0 = bezorgd, 1 = mislukt, 2 = deze telefoon wil het niet (meer)
pu_een() {
  IFS=, read -r p_id p_ep p_p2 p_au p_nm p_uit p_wie p_dt <<I
$1
I
  pu_ok "$p_ep" || return 2; [ -n "$2" ] && case " $p_uit " in *" $2 "*) return 2 ;; esac
  p_f=$PUR/b.$$; p_h=$(printf '%s' "$4" | "$HB" push "$PUK" "$(echo "$p_ep" | sed 's/^http:/https:/')" "$p_p2" "$p_au" "$p_f" 2>/dev/null) || { rm -f "$p_f"; return 1; }
  p_ur=normal; p_tl=86400; [ "$3" -ge 4 ] && { p_ur=high; p_tl=14400; }
  set -- -s -m 20 -o /dev/null -w '%{http_code}' -X POST -H "Authorization: $p_h" -H 'Content-Encoding: aes128gcm' -H 'Content-Type: application/octet-stream' -H "TTL: $p_tl" -H "Urgency: $p_ur" --data-binary "@$p_f" "$p_ep"
  p_c=$(curl "$@" 2>/dev/null); [ "$p_c" = 000 ] && p_c=$(curl --cacert "$DIR/cacert.pem" "$@" 2>/dev/null); rm -f "$p_f"
  case "$p_c" in
    20?) return 0 ;;
    404|410) pu_weg "$p_id"; echo "$(date '+%F %T') telefoon ${p_nm:-zonder naam} krijgt geen meldingen meer (app verwijderd of toestemming ingetrokken)" >> "$DATA/notify.log"; return 2 ;;
    *) return 1 ;;
  esac
}
# push_stuur TITEL TEKST SOORT PRIORITEIT [PAGINA]: naar elke telefoon die dit wil. 0 = overal gelukt, of niemand om te bereiken
push_stuur() {
  [ -s "$PUC" ] && [ -s "$PUK" ] || return 0
  hulp || return 1; mkdir -p "$PUR"; p_j="{\"t\":\"$(pu_js "$1")\",\"b\":\"$(pu_js "$2")\",\"k\":\"$3\",\"p\":${4:-3},\"u\":\"$5\",\"d\":$(date +%s)}"; p_m=0
  cp "$PUC" "$PUR/lijst.$$"; while IFS= read -r p_r; do [ -n "$p_r" ] || continue; pu_een "$p_r" "$3" "${4:-3}" "$p_j"; [ $? -eq 1 ] && p_m=1; done < "$PUR/lijst.$$"; rm -f "$PUR/lijst.$$"; return $p_m
}
