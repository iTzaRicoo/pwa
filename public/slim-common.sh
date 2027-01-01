# Gedeeld door cgi-bin/slim en toon-monitor.sh: uurprijzen (dynamisch contract) en slim schakelen.
# Nodig: $DATA, hw-common.sh. Alle instellingen zijn kommabestanden die nooit als shell worden ingelezen.
#   $DATA/prijs.csv      aan,opslag,eb,aftrek,btw,limiet,dag,gasopslag,gaseb,vast   (euro incl. btw; eb leeg = automatisch)
#   $DATA/prijs/uur.csv  epoch (begin van het uur),marktprijs per kWh ZONDER btw     (400 dagen)
#   $DATA/prijs/gas.csv  epoch (begin van de gasdag),marktprijs per m³ ZONDER btw
#   $DATA/slim.csv       regels, op volgorde van voorrang:
#                        id,aan,soort,type,apparaat,naam,p1,p2,p3,p4,minaan,van,tot
#        soort zon:      p1 = watt teruglevering, p2 = minuten, p3 = watt van het net, p4 = minuten
#        soort goedkoop: p1 = aantal goedkoopste uren (los)      soort blok: p1 = uren achter elkaar
#        soort onder:    p1 = prijsgrens (euro per kWh, alles erbij)
#        type hw = HomeWizard-socket (adres), zw = Z-Wave-stekker (uuid); van/tot als UUMM (0..2400)
#   $DATA/slim-aan/<id>  bestaat zolang een regel het apparaat aan houdt (inhoud: tijdstip van aanzetten).
#                        Staat op /mnt/data, zodat een regel na een herstart van de Toon weet wat hij aanzette.
PD="$DATA/prijs"; PC="$DATA/prijs.csv"; SC="$DATA/slim.csv"; SA="$DATA/slim-aan"; SR="${TPWA_RUN:-/tmp}/tpwa-slim"; SL="$DATA/slim.log"
SZW="${ST:-${TPWA_RUN:-/tmp}/tpm}/zw"; STOON=${TOON_URL:-${TOON_LOCAL:-http://127.0.0.1}}
EZ=${TPWA_EZ:-https://public.api.energyzero.nl/public/v1/prices}; EE=${TPWA_EE:-https://price-graph.mijn.easyenergy.com/api/prices}
# energiebelasting voor huishoudens (eerste schijf, incl. 21% btw) per jaar; onbekende latere jaren: het laatste jaar
EBE="2025:0.12286 2026:0.11085 2027:0.10650"; EBG="2025:0.69957 2026:0.72680 2027:0.74570"

# awk-functies. BusyBox awk op de Toon heeft geen mktime; daarom rekenen met dagnummers en de Europese zomertijdregel.
AWKL='function dn(y,m,d){if(m<3){y--;m+=12} return 365*y+int(y/4)-int(y/100)+int(y/400)+int((153*(m-3)+2)/5)+d-719469}
function lsu(y,m, d){d=dn(y,m,31);return d-(d+4)%7}
function yr(t){return 1970+int(t/31556952)}
function off(t, y){y=yr(t);return (t>=lsu(y,3)*86400+3600&&t<lsu(y,10)*86400+3600)?7200:3600}
function lh(t){return int(((t+off(t))%86400)/3600)}
function ly(t, y){t+=off(t);y=yr(t)+1;while(dn(y,1,1)*86400>t)y--;return y}
function tb(s,y, a,n,i,b,v){n=split(s,a," ");for(i=1;i<=n;i++){split(a[i],b,":");if(i==1||b[1]+0<=y)v=b[2]}return v}
function eb(t){return EBV!=""?EBV+0:tb(EBE,ly(t))}
function allin(t,p){return p*1.21+OPS+eb(t)}
function hh(t){return sprintf("%02d:00",lh(t))}
function eu(v, s){s=sprintf("%.2f",v<0?-v:v);sub(/\./,",",s);return (v<0?"-":"") "€ " s}'

p_conf() { # leest de prijsinstellingen; alleen cijfers komen erdoor
  P_ON=0; P_OPS=0; P_EB=""; P_AFT=0; P_BTW=0; P_LIM=0.20; P_DAG=0; P_GOPS=0; P_GEB=""; P_VAST=0
  [ -s "$PC" ] && head -n 1 "$PC" | grep -qE '^[01],[0-9.]+,[0-9.]*,[0-9.]+,[01],[0-9.]+,[01],[0-9.]+,[0-9.]*,[0-9.]+$' || return 0
  IFS=, read -r P_ON P_OPS P_EB P_AFT P_BTW P_LIM P_DAG P_GOPS P_GEB P_VAST < "$PC"; return 0
}
pawk() { awk -v OPS="$P_OPS" -v EBV="$P_EB" -v EBE="$EBE" "$@"; }

# ---- prijzen ophalen ----
CAP="$DIR/cacert.pem"
pget() { curl -fsS -m 25 "$1" 2>/dev/null || curl -fsS -m 25 --cacert "$CAP" "$1" 2>/dev/null; }
# EnergyZero: {"base":[{"start":"2026-12-21T23:00:00Z","end":..,"price":{"value":"0.13"}},..],"base_with_vat":[..]..} (UTC)
p_ez() { tr -d ' \n\r\t' | sed 's/"[a-z_A-Z]*":\[/\n&\n/g; s/},{/}\n{/g' | awk "$AWKL"'
  /^"[a-zA-Z_]*":\[$/{k=$0;next}
  k=="\"base\":["{ if(match($0,/"start":"[0-9T:-]+/)){s=substr($0,RSTART+9,19); if(match($0,/"value":"?-?[0-9.]+([eE][-+]?[0-9]+)?/)){v=substr($0,RSTART+8,RLENGTH-8);gsub(/"/,"",v);
    if(v+0>-5&&v+0<10) printf "%d,%.5f\n", dn(substr(s,1,4)+0,substr(s,6,2)+0,substr(s,9,2)+0)*86400+substr(s,12,2)*3600+substr(s,15,2)*60, v} } }'; }
# easyEnergy: {"prices":[{"from":"2026-12-22T00:00:00.0000000","price":0.1438,..}]} (Nederlandse tijd, zonder tijdzone)
p_ee() { tr -d ' \n\r\t' | sed 's/},{/}\n{/g' | awk "$AWKL"'
  match($0,/"from":"[0-9T:-]+/){s=substr($0,RSTART+8,19); if(match($0,/"price":-?[0-9.]+([eE][-+]?[0-9]+)?/)){v=substr($0,RSTART+8,RLENGTH-8);
    t=dn(substr(s,1,4)+0,substr(s,6,2)+0,substr(s,9,2)+0)*86400+substr(s,12,2)*3600+substr(s,15,2)*60; u=t-7200; if(off(u)!=7200)u=t-3600; if(u<=pv)u=pv+3600; pv=u;
    if(v+0>-5&&v+0<10) printf "%d,%.5f\n", u, v} }'; }
# p_merge BESTAND: regels van stdin toevoegen; nieuwe waarden gaan voor, ouder dan 400 dagen gaat weg
p_merge() { cat > "$SR/merge.$$"; [ -s "$SR/merge.$$" ] || { sl_rm merge.$$; return 1; }
  { cat "$SR/merge.$$"; cat "$1" 2>/dev/null; } | awk -F, -v o=$(( $(date +%s) - 34560000 )) '$1>=o&&$2!=""&&!($1 in s){s[$1]=1;print}' | sort -n -t, -k1,1 > "$1.$$" && mv "$1.$$" "$1"; sl_rm merge.$$; return 0; }
sl_rm() { for x in "$@"; do rm -f "${SR:?}/${x:?}"; done; }
p_last() { l=$(tail -n 1 "$PD/uur.csv" 2>/dev/null | cut -d, -f1); echo "${l:-0}"; }
# datum N dagen verder, in het gevraagde formaat (BusyBox date kent @epoch)
p_day() { date -d "@$(( $(date +%s) + $1 * 86400 ))" "$2" 2>/dev/null; }
p_fetch() { # vandaag en (als ze er zijn) morgen; 0 = er kwamen prijzen binnen
  mkdir -p "$PD" "$SR"; OK=1; B4=$(p_last)
  for d in 0 1; do pget "$EZ?energyType=ENERGY_TYPE_ELECTRICITY&date=$(p_day $d +%d-%m-%Y)&interval=INTERVAL_HOUR" | p_ez | p_merge "$PD/uur.csv" && OK=0; [ $d = 0 ] && [ $OK = 1 ] && break; done
  # tweede bron als de eerste niets gaf, of als morgen er na 15:00 nog niet is
  { [ $OK = 1 ] || { [ "$(date +%H)" -ge 15 ] && [ "$(p_last)" = "$B4" ]; }; } && pget "$EE?start=$(p_day 0 +%Y-%m-%d)&end=$(p_day 1 +%Y-%m-%d)&type=electricity&granularity=hour" | p_ee | p_merge "$PD/uur.csv" && OK=0
  pget "$EZ?energyType=ENERGY_TYPE_GAS&date=$(p_day 0 +%d-%m-%Y)&interval=INTERVAL_DAY" | p_ez | p_merge "$PD/gas.csv"
  if [ $OK = 0 ]; then date +%s > "$PD/tijd"; [ -f "$PD/fout" ] && mv "$PD/fout" "$SR/fout.oud"; else date '+%F %T' > "$PD/fout"; fi
  return $OK
}
p_hist() { # eenmalig de laatste 35 dagen, zodat ook de kosten van de afgelopen maand kloppen
  mkdir -p "$PD" "$SR"; [ -f "$PD/hist" ] && return 0
  pget "$EE?start=$(p_day -35 +%Y-%m-%d)&end=$(p_day 0 +%Y-%m-%d)&type=electricity&granularity=hour" | p_ee > "$SR/hist"; [ -s "$SR/hist" ] || return 1
  # wat er al staat gaat voor: dat is van de eerste bron
  { cat "$PD/uur.csv" 2>/dev/null; cat "$SR/hist"; } > "$SR/hist2"; p_merge "$PD/uur.csv" < "$SR/hist2" && date +%s > "$PD/hist"; sl_rm hist hist2
}
# vlak na het opstarten kan de klok van de Toon nog jaren achterlopen: dan niets doen
kloktijd() { [ "$(date +%s)" -gt 1760000000 ]; }
# seconden sinds middernacht (plaatselijke tijd van de Toon)
p_sec() { date +%H:%M:%S | awk -F: '{print $1*3600+$2*60+$3}'; }
p_need() { # vandaag / morgen / niets
  l=$(p_last); s=$(p_sec); mid=$(( $(date +%s) - s + 86400 ))
  [ $l -lt $(( mid - 7200 )) ] && { echo vandaag; return 0; }
  # nieuwe prijzen komen rond 13:00; elke Toon wacht een eigen aantal minuten, zodat ze niet allemaal tegelijk vragen
  # spreiding per Toon uit het token (md5sum: de Toon 2 heeft geen cksum)
  _ph=$(md5sum "$DATA/token" 2>/dev/null | cut -c1-4); j=$(( 0x${_ph:-0} % 1200 )); [ $s -ge $(( 47400 + ${j:-0} )) ] && [ $l -lt $(( mid + 79200 )) ] && { echo morgen; return 0; }
  return 1
}
# p_text MIDDERNACHT: bericht over de prijzen van die dag; leeg als er niets bijzonders is (tenzij P_DAG=1)
p_text() {
  pawk -F, -v a="$1" -v z="$(( $1 + 86400 ))" -v L="$P_LIM" -v D="$P_DAG" "$AWKL"'
  function rng(f, i,s,e,o){s="";for(i=1;i<=n;i++){if(f=="L"?A[i]<=L+0:M[i]<0){if(s=="")s=T[i];e=T[i]+3600}else if(s!=""){if(o!="")o=o ", ";o=o hh(s) "-" hh(e);s=""}}if(s!=""){if(o!="")o=o ", ";o=o hh(s) "-" hh(e)}return o}
  $1>=a&&$1<z{n++;T[n]=$1;M[n]=$2+0;A[n]=allin($1,$2)}
  END{if(n<20)exit; mx=1;for(i=2;i<=n;i++)if(A[i]>A[mx])mx=i; b=0;for(i=1;i+2<=n;i++){s=A[i]+A[i+1]+A[i+2];if(!b||s<bs){b=i;bs=s}}
    lo=rng("L");ne=rng("N"); if(D+0==0&&lo==""&&ne=="")exit
    printf "Goedkoopst: %s-%s (gemiddeld %s). Duurst: %s (%s).", hh(T[b]), hh(T[b]+10800), eu(bs/3), hh(T[mx]), eu(A[mx])
    if(lo!="")printf " Onder %s: %s.", eu(L), lo
    if(ne!="")printf " Marktprijs onder nul: %s. Terugleveren levert dan niets op of kost geld.", ne }' "$PD/uur.csv" 2>/dev/null
}

# ---- slim schakelen ----
sl_log() { echo "$(date '+%F %H:%M') $*" >> "$SL"; [ "$(wc -l < "$SL")" -gt 300 ] && { tail -n 200 "$SL" > "$SL.t"; mv "$SL.t" "$SL"; }; return 0; }
zf() { echo "$1" | sed -n "s/.*\"$2\": *\"\\{0,1\\}\\([^\",}]*\\)\"\\{0,1\\}.*/\\1/p" | head -n 1; }
# net_w: vermogen op de slimme meter in watt; negatief = teruglevering. Leeg = onbekend.
net_w() {
  if [ "$HW_ON" = 1 ]; then   # HomeWizard aan: nooit de meetadapter gebruiken
    [ -f "$HWR/now" ] && awk -F, -v n="$(date +%s)" 'NR==1&&n-$1<150&&$7~/^-?[0-9]+$/{print $7}' "$HWR/now"; return 0; fi
  if [ -s "$SZW" ]; then
    N=$(awk '/"type": *"elec_(delivered|received)_/{ if(match($0,/"CurrentElectricityFlow": *"?-?[0-9.]+/)){v=substr($0,RSTART,RLENGTH);sub(/.*[ ":]/,"",v); if($0~/"type": *"elec_received_/){v=-v;r=1} s+=v;n++} } END{if(n&&r)printf "%.0f",s}' "$SZW")
    [ -n "$N" ] && { echo "$N"; return 0; }; fi
  U=$(curl -s -m 8 "$STOON/happ_pwrusage?action=GetCurrentUsage" | tr -d ' \n'); [ -n "$U" ] || return 0
  a=$(echo "$U" | sed -n 's/.*"powerUsage":{[^}]*"value":"\{0,1\}\(-\{0,1\}[0-9.]*\).*/\1/p'); b=$(echo "$U" | sed -n 's/.*"powerProduction":{[^}]*"value":"\{0,1\}\([0-9.]*\).*/\1/p')
  [ -n "$a$b" ] && awk -v a="${a:-0}" -v b="${b:-0}" 'BEGIN{printf "%.0f", (b>0?-b:a)}'; return 0
}
# sl_state TYPE APPARAAT -> 1 aan, 0 uit, leeg = niet bereikbaar
sl_state() {
  case "$1" in
    hw) R=$(curl -s -m 4 "http://$2/api/v1/state"); echo "$R" | grep -q '"power_on" *: *true' && echo 1; echo "$R" | grep -q '"power_on" *: *false' && echo 0 ;;
    zw) L=$(grep "\"uuid\": *\"$2\"" "$SZW" 2>/dev/null | head -n 1); [ -n "$L" ] && [ "$(zf "$L" IsConnected)" != 0 ] || return 0
        case "$(zf "$L" TargetStatus)/$(zf "$L" CurrentState)" in *1*) echo 1 ;; *0*) echo 0 ;; esac ;;   # zelfde regel als de app
  esac; return 0
}
sl_switch() { # TYPE APPARAAT 0|1 ; 0 = gelukt
  case "$1" in
    hw) [ -f "$HWL" ] && awk -F, -v i="$2" '$1==i&&$2=="HWE-SKT"{f=1} END{exit !f}' "$HWL" || return 1
        V=false; [ "$3" = 1 ] && V=true; curl -s -m 5 -X PUT -H 'Content-Type: application/json' -d "{\"power_on\": $V}" "http://$2/api/v1/state" | grep -q "\"power_on\" *: *$V" ;;
    zw) curl -s -m 8 "$STOON/hdrv_zwave?action=basicCommand&uuid=$2&state=$3" | grep -q '"result" *: *"ok"' ;;
    *) return 1 ;;
  esac
}
sl_inwin() { # nu(UUMM) van tot
  [ "$2" = "$3" ] && return 0; [ "$2" = 0 ] && [ "$3" = 2400 ] && return 0
  if [ "$2" -lt "$3" ]; then [ "$1" -ge "$2" ] && [ "$1" -lt "$3" ]; else [ "$1" -ge "$2" ] || [ "$1" -lt "$3" ]; fi
}
# sl_plan SOORT P1 VAN TOT [plan]: prijsregels. Zonder 'plan': "1 begin" (nu aan), "0 begin" (nu uit), "- begin" (geen
# prijs bekend); begin = start van het tijdvak. Met 'plan': de gekozen uren (epochs) van dit of het volgende tijdvak.
sl_plan() {
  tail -n 120 "$PD/uur.csv" 2>/dev/null | pawk -F, -v now="$(date +%s)" -v m="$1" -v N="$2" -v f="$3" -v g="$4" -v pl="${5:-}" "$AWKL"'
  $2!=""&&$1>=now-172800{P[$1]=$2+0}
  END{ N+=0; c=now-now%3600; fh=int(f/100)%24; th=int((g+59)/100)%24
    if(pl!=""&&fh!=th){h=lh(c);w=fh<th?(h>=fh&&h<th):(h>=fh||h<th);if(!w)for(i=0;i<25&&lh(c)!=fh;i++)c+=3600}
    s=c;for(i=0;i<25&&lh(s)!=fh;i++)s-=3600; e=c+3600;for(i=0;i<25&&lh(e)!=th;i++)e+=3600
    if(m=="onder"){for(t=s;t<e;t+=3600)if((t in P)&&allin(t,P[t])<=N)C[t]=1}
    else if(m=="goedkoop"){for(t=s;t<e;t+=3600)if(t in P){r=0;for(u=s;u<e;u+=3600)if((u in P)&&(P[u]<P[t]||(P[u]==P[t]&&u<t)))r++;if(r<N)C[t]=1}}
    else if(m=="blok"){b=0;for(t=s;t+N*3600<=e;t+=3600){q=0;k=1;for(u=t;u<t+N*3600;u+=3600){if(!(u in P)){k=0;break}q+=P[u]}if(k&&(!b||q<bq-0.0000001)){b=t;bq=q}}if(b)for(u=b;u<b+N*3600;u+=3600)C[u]=1}
    if(pl!=""){for(t=s;t<e;t+=3600)if(t in C)printf "%s%d",(o++?",":""),t;exit}
    z="-"; if(c in P){z=0; if(c in C)z=1} print z, s }'
}
sl_on() { # id type apparaat naam reden
  if sl_switch "$2" "$3" 1; then date +%s > "$SA/$1"; sl_rm $1.seen $1.fail $1.imp; sl_log "$4 aan: $5"; return 0; fi
  sl_fail "$1" "$4" aan; return 1; }
sl_free() { rm -f "${SA:?}/${1:?}"; sl_rm $1.seen $1.fail $1.imp $1.cand; }
sl_off() {
  if sl_switch "$2" "$3" 0; then sl_free "$1"; date +%s > "$SR/$1.uit"; sl_log "$4 uit: $5"; return 0; fi
  sl_fail "$1" "$4" uit; return 1; }
sl_fail() { f=$(( $(cat "$SR/$1.fail" 2>/dev/null || echo 0) + 1 )); echo $f > "$SR/$1.fail"
  [ $f = 5 ] && { sl_log "$2: $3zetten lukt niet (5 keer geprobeerd)"; on SLIM && send "Slim schakelen" "$2 $3zetten lukt niet. Is de stekker bereikbaar en niet vergrendeld?" "" 4 warning; }; return 0; }
# sl_since NAAM: seconden sinds deze toestand begon (begint nu als hij nog niet liep)
sl_since() { c=$(cat "$SR/$1" 2>/dev/null); q=$(date +%s); [ -n "$c" ] && [ "$c" -le $q ] || { c=$q; echo $q > "$SR/$1"; }; echo $(( q - c )); }
sl_clear() { for f in "${SR:?}"/*."${1:?}"; do [ -f "$f" ] && rm -f "$f"; done; return 0; }

# slim_tick: elke minuut door toon-monitor.sh. Een regel zet alleen uit wat hij zelf heeft aangezet.
slim_tick() {
  [ -s "$SC" ] && kloktijd || return 0
  mkdir -p "$SR" "$SA"; p_conf; hw_conf; HMN=$(date +%H%M | sed 's/^0*\(.\)/\1/'); NET=$(net_w); NU=$(date +%s)
  [ -n "$NET" ] && echo "$NU,$NET" > "$SR/net"
  # ronde 1: uitzetten, laagste voorrang eerst; bij tekort hooguit één apparaat per ronde
  awk '{a[NR]=$0} END{for(i=NR;i>0;i--)print a[i]}' "$SC" > "$SR/om"; UITD=0
  while IFS=, read -r id aan srt typ dev nm p1 p2 p3 p4 mina van tot; do
    [ -n "$id" ] && [ -f "$SA/$id" ] || continue
    t0=$(cat "$SA/$id"); age=$(( NU - ${t0:-0} )); [ $age -ge 0 ] || { echo $NU > "$SA/$id"; age=0; }   # klok teruggezet
    [ "$aan" = 1 ] || { sl_off $id $typ "$dev" "$nm" "regel uitgezet"; continue; }
    if [ $age -gt 150 ] && [ "$(sl_state $typ "$dev")" = 0 ]; then   # twee keer achter elkaar uit gezien: iemand heeft hem uitgezet
      if [ -f "$SR/$id.seen" ]; then sl_free $id; echo $(( NU + 14400 )) > "$SR/$id.pauze"; [ $srt = blok ] && echo $NU > "$SA/$id.klaar"; sl_log "$nm is met de hand uitgezet: deze regel wacht 4 uur"; else echo 1 > "$SR/$id.seen"; fi
      continue; fi
    sl_rm $id.seen
    sl_inwin $HMN $van $tot || { sl_off $id $typ "$dev" "$nm" "buiten de ingestelde tijd"; continue; }
    case $srt in
      zon)
        if [ -z "$NET" ]; then L=$(cut -d, -f1 "$SR/net" 2>/dev/null); [ $(( NU - ${L:-0} )) -gt 300 ] && sl_off $id $typ "$dev" "$nm" "al 5 minuten geen meterstand"; continue; fi
        if [ "$NET" -gt "$p3" ]; then s=$(sl_since $id.imp)
          [ $UITD = 0 ] && [ $s -ge $(( p4 * 60 - 5 )) ] && [ $age -ge $(( mina * 60 - 5 )) ] && sl_off $id $typ "$dev" "$nm" "$NET W van het net" && { UITD=1; sl_clear imp; }
        else sl_rm $id.imp; fi ;;
      blok) [ $age -ge $(( p1 * 3600 - 90 )) ] && sl_off $id $typ "$dev" "$nm" "$p1 uur aan geweest" && echo $NU > "$SA/$id.klaar" ;;
      *) [ "$P_ON" = 1 ] || { sl_off $id $typ "$dev" "$nm" "uurprijzen staan uit"; continue; }
         set -- $(sl_plan $srt $p1 $van $tot)
         [ "$1" = 1 ] || { [ $age -ge $(( mina * 60 - 5 )) ] && sl_off $id $typ "$dev" "$nm" "$([ "$1" = 0 ] && echo "goedkope uren voorbij" || echo "geen prijs bekend")"; } ;;
    esac
  done < "$SR/om"
  # ronde 2: aanzetten, hoogste voorrang eerst; op overschot hooguit één apparaat per ronde
  AAND=$UITD
  while IFS=, read -r id aan srt typ dev nm p1 p2 p3 p4 mina van tot; do
    [ -n "$id" ] || continue
    [ "$aan" = 1 ] && [ ! -f "$SA/$id" ] || { sl_rm $id.cand; continue; }
    P=$(cat "$SR/$id.pauze" 2>/dev/null); if [ -n "$P" ]; then [ $NU -lt $P ] && [ $(( P - NU )) -le 14400 ] && { sl_rm $id.cand; continue; }; sl_rm $id.pauze; fi
    sl_inwin $HMN $van $tot || { sl_rm $id.cand; continue; }
    case $srt in
      zon)
        [ -n "$NET" ] && [ "$NET" -le "$(( -p1 ))" ] || { sl_rm $id.cand; continue; }
        s=$(sl_since $id.cand); u=$(cat "$SR/$id.uit" 2>/dev/null); u=${u:-0}; [ $u -le $NU ] || u=0
        [ $AAND = 0 ] && [ $s -ge $(( p2 * 60 - 5 )) ] && [ $(( NU - u )) -ge 300 ] && [ "$(sl_state $typ "$dev")" = 0 ] || continue
        sl_on $id $typ "$dev" "$nm" "$(( -NET )) W teruglevering" && { AAND=1; sl_clear cand; } ;;
      *)
        [ "$P_ON" = 1 ] || continue; set -- $(sl_plan $srt $p1 $van $tot); [ "$1" = 1 ] || continue
        if [ $srt = blok ]; then K=$(cat "$SA/$id.klaar" 2>/dev/null); [ "${K:-0}" -ge "$2" ] && continue; fi
        [ "$(sl_state $typ "$dev")" = 0 ] || continue
        pr=$(pawk -F, -v c=$(( NU - NU % 3600 )) "$AWKL"'$1==c{print eu(allin($1,$2))}' "$PD/uur.csv"); sl_on $id $typ "$dev" "$nm" "stroom kost nu $pr per kWh" ;;
    esac
  done < "$SC"
  return 0
}

# prijs_tick: elke minuut door toon-monitor.sh; haalt prijzen op als dat nodig is en stuurt één bericht per dag
prijs_tick() {
  p_conf; [ "$P_ON" = 1 ] && kloktijd || return 0; mkdir -p "$PD" "$SR"
  if W=$(p_need); then T=$(cat "$SR/haal" 2>/dev/null); [ $(( $(date +%s) - ${T:-0} )) -ge 900 ] || return 0
    date +%s > "$SR/haal"; p_fetch || { [ "$W" = vandaag ] && on PRICE && cool prijsweg 86400 && send "Uurprijzen" "De stroomprijzen van vandaag zijn niet op te halen. Regels op prijs staan daardoor stil."; return 0; }; fi
  [ -f "$PD/hist" ] || { T=$(cat "$SR/histt" 2>/dev/null); [ $(( $(date +%s) - ${T:-0} )) -ge 21600 ] && { date +%s > "$SR/histt"; p_hist; }; }
  D=$(( $(date +%s) - $(p_sec) + 86400 )); K=$(date +%Y%m%d); [ "$(p_last)" -ge $(( D + 72000 )) ] && [ "$(cat "$PD/gemeld" 2>/dev/null)" != "$K" ] || return 0
  echo "$K" > "$PD/gemeld"; on PRICE || return 0
  M=$(p_text $D); [ -n "$M" ] && send "Stroomprijs morgen" "$M" "" 3 zap
  return 0
}
