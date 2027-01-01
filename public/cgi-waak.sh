#!/bin/sh
# cgi-bin/waak: kosten uitgelegd en ketelwacht (altijd met tok=<token>). Alleen lezen.
#   op=get            uitleg van de laatste dag, de dagen van de afgelopen maand, en de ketelwacht
#   op=dag&d=ymd      uitleg van een andere dag
DIR=__DIR__
. "$DIR/cgi-common.sh"; . "$DIR/hw-common.sh"; . "$DIR/slim-common.sh"; . "$DIR/klimaat-common.sh"; . "$DIR/waak-common.sh"
json_hdr
check_access; recht waak "$(arg op)"
case "$(arg op)" in
  get)
    U=$(uitleg ""); printf '{"ok":true,"plaats":%s,"prijs":%s,"uitleg":%s,"dagen":[' "$([ -n "$(kc LAT "")" ] && echo true || echo false)" "$(p_conf; { [ "$P_ON" = 1 ] || [ -s "$DATA/tarief.csv" ]; } && echo true || echo false)" "${U:-{\"n\":0\}}"
    tail -n 30 "$WD" 2>/dev/null | awk -F, 'function k(v){return v==""?"null":v} $5!=""||$6!=""{printf "%s[%s,%s,%s,%s,%s]",(n++?",":""),$1,k($5),k($6),($8!=""||$9!="")?sprintf("%.2f",$8+$9):"null",k($4)}'
    printf '],"ketel":['; ketel_kijk | awk -F'|' '{gsub(/["\\]/,"");printf "%s{\"id\":\"%s\",\"staat\":\"%s\",\"tekst\":\"%s\"}",(n++?",":""),$1,$2,$3}'
    N=$(ketel_nu); printf '],"nu":"%s"}\n' "$(printf '%s' "${N#*|}" | json)" ;;
  dag) D=$(arg d); echo "$D" | grep -qE '^20[0-9]{6}$' || fail "dag"; U=$(uitleg "$D"); printf '{"ok":true,"uitleg":%s}\n' "${U:-{\"n\":0\}}" ;;
  *) fail "op niet toegestaan" ;;
esac
