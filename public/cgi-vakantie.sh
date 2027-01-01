#!/bin/sh
# cgi-bin/vakantie: warm terug en vakantiewacht (altijd met tok=<token>). De vakantie zelf plant de app op de Toon.
#   op=get                     instellingen, en of er nu een vakantie loopt
#   op=set&warm=0|1&wacht=0|1
DIR=__DIR__
. "$DIR/cgi-common.sh"; . "$DIR/hw-common.sh"; . "$DIR/slim-common.sh"; . "$DIR/klimaat-common.sh"; . "$DIR/vakantie-common.sh"
json_hdr
check_access; recht vakantie "$(arg op)"
case "$(arg op)" in
  get)
    M=null; TE=null; [ -f "$VKT" ] && TE=$(tr -cd '0-9' < "$VKT"); T=$(v_kamer currentTemp); S=$(vv_rate); W=$(arg van); if int "$W" 600 3000; then T=$W; fi
    [ -n "$T" ] && M=$(v_vooraf "$(date +%s)" "$T")
    printf '{"ok":true,"warm":%s,"wacht":%s,"terug":%s,"vooraf":%s,"snelheid":%s,"geleerd":%s}\n' "$(vc WARM 0)" "$(vc WACHT 0)" "${TE:-null}" "${M:-null}" "${S%% *}" "$(echo "$S" | grep -q geleerd && echo true || echo false)" ;;
  set)
    A=$(arg warm); B=$(arg wacht); A=${A:-$(vc WARM 0)}; B=${B:-$(vc WACHT 0)}; { [ "$A" = 0 ] || [ "$A" = 1 ]; } && { [ "$B" = 0 ] || [ "$B" = 1 ]; } || fail "0 of 1"
    mon_start; printf 'WARM=%s\nWACHT=%s\n' "$A" "$B" > "$VKC.t" && mv "$VKC.t" "$VKC"; echo '{"ok":true}' ;;
  *) fail "op niet toegestaan" ;;
esac
