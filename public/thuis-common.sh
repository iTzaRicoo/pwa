# Gedeeld door toon-monitor.sh, cgi-thuis.sh, uninstall.sh en rollback.sh: wie is er thuis?
# Is iedereen weg, dan gaat de verwarming op Weg; komt er iemand thuis, dan loopt het programma weer verder.
# Hoe de Toon dat weet: elke telefoon in huis heeft een vast adres op de wifi. Eens per minuut stuurt de Toon een leeg
# pakketje naar die telefoons; zijn ze er, dan staan ze in /proc/net/arp. Er hoeft niets op de telefoon te draaien.
# Een slapende telefoon antwoordt soms even niet: daarom telt iemand pas als weg na MIN minuten stilte.
#   $DATA/thuis.conf    AAN=0|1  MIN=10..120  VV=0|1 (warm voor je gewone thuiskomst)   alleen getallen
#   $DATA/thuis.csv     id,naam,mac,ip,sleutel      (sleutel: voor de snelkoppeling 'ik ga weg' en 'ik kom eraan')
#   $DATA/thuis.actief  tijd programma stand setpoint   bestaat zolang DEZE regeling de verwarming op Weg houdt
#   $DATA/thuis.log     tijd,weekdag,minuut             wanneer de eerste weer thuiskwam (leert je gewone tijd)
# Van de verwarming blijft hij af als er een vakantie of Boost loopt, als het programma uit staat of wordt vastgehouden,
# en als iemand de temperatuur met de hand verandert terwijl iedereen weg is.
THC=$DATA/thuis.conf; THL=$DATA/thuis.csv; THA=$DATA/thuis.actief; THG=$DATA/thuis.log; THR=${TPWA_RUN:-/tmp}/tpwa-thuis
THT=${TOON_URL:-${TOON_LOCAL:-http://127.0.0.1}}; THARP=${TPWA_ARP:-/proc/net/arp}
tc() { h_v=$(sed -n "s/^$1=\([0-9]\{1,6\}\)\$/\1/p" "$THC" 2>/dev/null | head -n 1); echo "${h_v:-$2}"; }
# adres bij een mac, en andersom; alleen wie nu echt antwoordt (vlag 0x2)
th_ip() { awk -v m="$1" 'NR>1&&tolower($4)==m&&$3=="0x2"{print $1;exit}' "$THARP" 2>/dev/null; }
th_mac() { awk -v i="$1" 'NR>1&&$1==i&&$3=="0x2"&&$4!="00:00:00:00:00:00"{print tolower($4);exit}' "$THARP" 2>/dev/null; }
# kleine aantekeningen in het werkgeheugen ($THR): vergeten
th_rm() { for h_f in "$@"; do rm -f "${THR:?}/${h_f:?}"; done; }
th_info() { h_j=$(curl -s -m 8 "$THT/happ_thermstat?action=getThermostatInfo"); h_g() { printf '%s' "$h_j" | sed -n "s/.*\"$1\": *\"\{0,1\}\(-\{0,1\}[0-9]*\).*/\1/p"; }
  h_T=$(h_g currentTemp); h_S=$(h_g currentSetpoint); h_P=$(h_g programState); h_A=$(h_g activeState); [ -n "$h_T" ] && [ -n "$h_P" ] && [ -n "$h_A" ]; }
th_zet() { curl -s -m 8 "$THT/happ_thermstat?action=changeSchemeState&state=$1&temperatureState=$2" | grep -q '"result" *: *"ok"'; }
th_status() { mkdir -p "$THR"; echo "$1|$2|$(date +%s)" > "$THR/status"; }
th_uur() { printf '%d:%02d' $(($1 / 60)) $(($1 % 60)); }
# th_er ID: 0 = thuis. De telefoon zelf kan het ook melden: 'weg' en 'onderweg' (snelkoppeling)
th_er() {
  h_n=$(date +%s); [ -f "$THR/$1.gezien" ] || echo "$h_n" > "$THR/$1.gezien"; h_z=$(cat "$THR/$1.gezien")   # net opgestart: eerst een kans geven
  if [ -f "$THR/$1.meld" ]; then read -r h_mt h_ms < "$THR/$1.meld"; h_o=$((h_n - h_mt))
    case "$h_ms" in
      weg) # net weggelopen: de telefoon zit nog even op de wifi. Is hij er na een kwartier nog, dan is hij niet weg
        if [ $h_o -lt 900 ] || [ "$h_z" -lt $((h_mt + 900)) ]; then return 1; fi; th_rm "$1.meld" ;;
      onderweg) [ $h_o -lt 10800 ] && [ $h_o -ge 0 ] && return 0; th_rm "$1.meld" ;;
      *) th_rm "$1.meld" ;;
    esac; fi
  [ $((h_n - h_z)) -lt $(( $(tc MIN 20) * 60 )) ]
}
# de gewone tijd van thuiskomen vandaag, in minuten na middernacht; leeg als er geen duidelijke gewoonte is.
# Zelfde weekdag (minstens 3 keer), anders alle werkdagen of weekenddagen (minstens 5 keer); hooguit een uur spreiding.
th_gewoon() {
  awk -F, -v w="$(date +%w)" -v o=$(( $(date +%s) - 6048000 )) '
    function med(f, i,j,k,t,a,q){k=0;for(i=n;i>=1&&k<8;i--)if(f==1?W[i]==w:((W[i]%6==0)==(w%6==0)))a[++k]=M[i]+0;if(k<(f==1?3:5))return "";for(i=2;i<=k;i++){t=a[i];for(j=i-1;j>=1&&a[j]>t;j--)a[j+1]=a[j];a[j+1]=t}q=a[int(k*3/4+0.75)]-a[int(k/4)+1];return q<=60?a[int((k+1)/2)]:""}
    $1>=o{n++;W[n]=$2+0;M[n]=$3}
    END{m=med(1);if(m=="")m=med(2);print m}' "$THG" 2>/dev/null
}
# iedereen weer thuis, of de regeling gaat uit: het programma loopt verder alsof er niets gebeurd is
th_terug() {
  [ -f "$THA" ] || return 0; read -r h_t h_ps h_as h_sp < "$THA"
  th_info || return 1
  if [ "$h_P" = 8 ] && [ "$h_A" = 3 ]; then th_zet 1 "${h_as:-1}" || return 1; klog "aanwezigheid: programma loopt weer ($1)"; fi
  rm -f "$THA"; th_rm voor; return 0
}
thuis_tick() {
  mkdir -p "$THR"
  if [ "$(tc AAN 0)" != 1 ] || [ ! -s "$THL" ]; then th_terug "uitgezet"; th_status uit "Staat uit"; return 0; fi
  kloktijd || return 0; h_nu=$(date +%s); h_wek=""; h_al=0; h_iem=""; h_echt=0
  # de uitslag van het wekken van vorige minuut staat nu in de tabel
  while IFS=, read -r h_id h_nm h_mac h_ip h_k; do [ -n "$h_id" ] || continue
    h_x=$(th_ip "$h_mac"); if [ -n "$h_x" ]; then h_echt=1; echo "$h_nu" > "$THR/$h_id.gezien"; [ "$h_x" = "$h_ip" ] || echo "$h_id $h_x" >> "$THR/nieuw"; h_wek="$h_wek $h_x"
      [ "$(cut -d' ' -f2 "$THR/$h_id.meld" 2>/dev/null)" = onderweg ] && th_rm "$h_id.meld"
    else h_wek="$h_wek $h_ip"; h_al=1; fi
    th_er "$h_id" && h_iem="$h_iem${h_iem:+, }$h_nm"
  done < "$THL"
  # een telefoon kreeg een ander adres: bewaren
  [ -f "$THR/nieuw" ] && { while read -r h_i h_x; do sed -i "s/^\($h_i,[^,]*,[^,]*\),[^,]*,/\1,$h_x,/" "$THL"; done < "$THR/nieuw"; th_rm nieuw; }
  if hulp; then "$HB" wek $h_wek 2>/dev/null; [ $h_al = 1 ] && [ $(( h_nu - $(cat "$THR/rond" 2>/dev/null || echo 0) )) -ge 600 ] && { echo "$h_nu" > "$THR/rond"; "$HB" rond 2>/dev/null; }; fi
  if [ -n "$h_iem" ]; then
    th_rm hand voor telaat
    if [ -f "$THR/allesweg" ] && [ $h_echt = 1 ]; then h_w=$(cat "$THR/allesweg"); th_rm allesweg
      # thuiskomst onthouden, als iedereen minstens anderhalf uur weg was
      [ $((h_nu - h_w)) -ge 5400 ] && { echo "$h_nu,$(date +%w),$(( $(p_sec) / 60 ))" >> "$THG"; tail -n 200 "$THG" > "$THG.t" && mv "$THG.t" "$THG"; }; fi
    if [ -f "$THA" ]; then
      th_terug "$h_iem is er weer" || { th_status fout "Er is iemand thuis, maar de Toon nam het programma nog niet aan. Ik probeer het zo opnieuw."; return 0; }
      if [ $h_echt = 1 ]; then h_x="Welkom thuis"; else h_x="$h_iem komt eraan"; fi; on THUIS && send "$h_x" "Het programma van de verwarming loopt weer." "" 2 house thuis; fi
    th_status thuis "$h_iem"; return 0
  fi
  [ -f "$THR/allesweg" ] || echo "$h_nu" > "$THR/allesweg"
  th_info || { th_status weg "Iedereen is weg. De thermostaat is nu niet te lezen."; return 0; }
  h_m=$(( $(p_sec) / 60 )); h_hand="Iedereen is weg. De temperatuur is met de hand gezet, dus die blijft zo."
  if [ -f "$THA" ]; then
    # met de hand veranderd terwijl iedereen weg is: dan is dat de bedoeling, en doen we niets meer tot er iemand thuis is
    if [ "$h_P" != 8 ] || [ "$h_A" != 3 ]; then rm -f "$THA"; echo 1 > "$THR/hand"; klog "aanwezigheid: met de hand veranderd, ik laat het zo"; th_status weg "$h_hand"; return 0; fi
    h_gw=""; [ "$(tc VV 0)" = 1 ] && [ ! -f "$THR/telaat" ] && h_gw=$(th_gewoon)
    if [ -n "$h_gw" ] && [ $h_m -lt $((h_gw + 60)) ]; then read -r h_t h_ps h_as h_sp < "$THA"; h_rl=$(vv_rate); h_ld=$(( (h_sp - h_T) * 60 / ${h_rl%% *} )); [ $h_ld -lt 0 ] && h_ld=0; [ $h_ld -gt 180 ] && h_ld=180
      if [ $h_m -ge $((h_gw - h_ld)) ]; then
        th_zet 1 "${h_as:-1}" && { rm -f "$THA"; echo "$h_gw" > "$THR/voor"; klog "aanwezigheid: alvast opwarmen, meestal is er om $(th_uur "$h_gw") iemand thuis"; }
        th_status voor "Alvast opwarmen: meestal is er rond $(th_uur "$h_gw") iemand thuis"; return 0; fi
      th_status weg "Iedereen is weg, de verwarming staat op Weg. Rond $(th_uur "$h_gw") is het weer warm."; return 0; fi
    th_status weg "Iedereen is weg, de verwarming staat op Weg."; return 0
  fi
  [ -f "$THR/hand" ] && { th_status weg "$h_hand"; return 0; }
  # alvast aan het opwarmen: kwam er een uur na de gewone tijd nog niemand, dan vandaag weer op Weg
  if [ -f "$THR/voor" ]; then h_gw=$(cat "$THR/voor"); [ $h_m -ge $((h_gw - 200)) ] && [ $h_m -lt $((h_gw + 60)) ] && { th_status voor "Alvast opwarmen: meestal is er rond $(th_uur "$h_gw") iemand thuis"; return 0; }; th_rm voor; echo 1 > "$THR/telaat"; fi
  [ -f "$DATA/boost" ] && { th_status weg "Iedereen is weg, maar er loopt een Boost."; return 0; }
  case "$h_P" in 1|2) ;; 4|5) th_status weg "Iedereen is weg. De vakantiestand regelt de verwarming."; return 0 ;; *) th_status weg "Iedereen is weg. Het programma staat niet aan, dus ik doe niets."; return 0 ;; esac
  case "$h_A" in 0|1) ;; *) th_status weg "Iedereen is weg en de verwarming staat al laag."; return 0 ;; esac
  # eerst opschrijven, dan pas schakelen: zo weet de Toon na een stroomstoring nog dat hij het was
  echo "$h_nu $h_P $h_A $h_S" > "$THA.t" && mv "$THA.t" "$THA"
  if th_zet 8 3; then klog "aanwezigheid: iedereen is weg, verwarming op Weg"; th_status weg "Iedereen is weg, de verwarming staat op Weg."; on THUIS && send "Iedereen is weg" "De verwarming staat op Weg en gaat vanzelf weer aan als er iemand thuiskomt." "" 2 house thuis
  else rm -f "$THA"; th_status fout "De Toon nam de stand Weg niet aan"; fi
  return 0
}
