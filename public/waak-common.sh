# Gedeeld door toon-monitor.sh en cgi-waak.sh: één regel per dag bijhouden, en daarmee
#  1. uitleggen waarom een dag duurder of goedkoper was dan gewoon,
#  2. merken dat de ketel zich anders gaat gedragen (ketelwacht).
# $DATA/dag.csv: ymd,tin,tset,tbuiten,gas,in,uit,egas,estroom,brand,starts,vraag,druk     (leeg = niet gemeten; nooit verzonnen)
#   tin/tset gemiddelde kamertemperatuur en ingestelde temperatuur (honderdsten), tbuiten graden (Open-Meteo, daggemiddelde)
#   gas in dm3, in/uit in Wh (van en naar het net), egas/estroom in euro (estroom is min teruglevering)
#   brand = minuten dat de ketel stookte, starts = keren aangesprongen, vraag = minuten dat het te koud was, druk = CV-druk
# De eerste keer worden de laatste 30 dagen uit de meetgeschiedenis van de Toon gehaald, één dag per minuut.
WD=$DATA/dag.csv; WW=$DATA/dag-weer.csv; WR=${TPWA_RUN:-/tmp}/tpwa-waak; WT=${TOON_URL:-${TOON_LOCAL:-http://127.0.0.1}}
# w_nul N: begin (00:00 hier) van de dag N dagen geleden. Via het midden van de dag, zodat de zomertijd niets uitmaakt
w_nul() { w_m=$(( $(date +%s) - $(p_sec) )); w_t=$(( w_m - $1 * 86400 + 43200 )); w_s=$(date -d "@$w_t" +%H:%M:%S | awk -F: '{print $1*3600+$2*60+$3}'); echo $((w_t - w_s)); }
# w_stand SOORT VAN TOT: meterstanden 'tijd waarde' per uur (stand op dat tijdstip), van de P1-meter of van de Toon
w_stand() {
  if [ "$HW_ON" = 1 ]; then case $1 in gas) c=6 ;; nt) c=3 ;; lt) c=2 ;; pnt) c=5 ;; plt) c=4 ;; *) return 0 ;; esac
    awk -F, -v a=$(($2 - 7200)) -v z=$(($3 + 60)) -v c=$c '$1>=a&&$1<=z&&$c!=""{print $1,$c}' "$HWD/hour.csv" 2>/dev/null; return 0; fi
  case $1 in gas) l=gas_quantity ;; nt) l=elec_quantity_nt ;; lt) l=elec_quantity_lt ;; ont) l=elec_quantity_nt_orig ;; olt) l=elec_quantity_lt_orig ;; pnt) l=elec_quantity_nt_produ ;; plt) l=elec_quantity_lt_produ ;; esac
  curl -s -m 15 "$WT/hcb_rrd?action=getRrdData&loggerName=$l&rra=5yrhours&readableTime=0&nullForNaN=1&from=$(($2 - 7200))&to=$(($3 + 60))" | tr ',{}' '\n\n\n' | sed -n 's/^ *"\([0-9]\{9,11\}\)" *: *\([0-9][0-9.]*\) *$/\1 \2/p' | awk '$2>0' | sort -n
}
# weer per dag van de afgelopen maand (daggemiddelde buiten)
w_weer() {
  k_la=$(kc LAT ""); k_lo=$(kc LON ""); [ -n "$k_la" ] && [ -n "$k_lo" ] || return 1
  w_u="$KMETEO?latitude=$k_la&longitude=$k_lo&daily=temperature_2m_mean&past_days=31&forecast_days=1&timezone=Europe%2FAmsterdam"
  w_j=$(curl -fsS -m 25 "$w_u" 2>/dev/null || curl -fsS -m 25 --cacert "$DIR/cacert.pem" "$w_u" 2>/dev/null)
  printf '%s' "$w_j" | tr -d ' \n' | sed -n 's/.*"daily":{"time":\[\([^]]*\)\],"temperature_2m_mean":\[\([^]]*\)\]}.*/\1|\2/p' | awk -F'|' '{n=split($1,t,",");split($2,v,",");for(i=1;i<=n;i++){gsub(/["-]/,"",t[i]);if(v[i]!="null"&&v[i]!=""&&t[i]~/^[0-9]+$/)print t[i] "," v[i]}}' > "$WW.t"
  [ -s "$WW.t" ] && mv "$WW.t" "$WW"
}
# wat nog geen buitentemperatuur had krijgt die alsnog
w_vul() { [ -s "$WW" ] && [ -s "$WD" ] || return 0; awk -F, -v OFS=, 'NR==FNR{w[$1]=$2;next} $4==""&&($1 in w){$4=w[$1]} {print}' "$WW" "$WD" > "$WD.t" && mv "$WD.t" "$WD"; }
# dag_maak VAN TOT YMD: één regel
dag_maak() {
  w_k=$(awk -F, -v a="$1" -v z="$2" '$1>=a&&$1<z&&$2>0{n++;T+=$2;S+=$3;b=($4==1||$4==3);if(b){B++;if(!p)s++}p=b;if($3-$2>=30)v++} END{if(n>=600)printf "%.0f,%.0f|%d,%d,%d",T/n,S/n,B,s,v;else printf ",|,,"}' "$KCLIM" 2>/dev/null); [ -n "$w_k" ] || w_k=",|,,"
  p_conf; hw_conf; w_tf=""; [ -s "$DATA/tarief.csv" ] && w_tf=$(head -n 1 "$DATA/tarief.csv" | grep -E '^[0-9.,]+$')
  w_g=$( { [ "$P_ON" = 1 ] && { awk -F, -v a="$1" -v z="$2" '$1>=a&&$1<z{print "P",$1,$2}' "$PD/uur.csv" 2>/dev/null; awk -F, -v z="$2" '$1<z{print "G",$1,$2}' "$PD/gas.csv" 2>/dev/null; }
    for w_l in gas nt lt ont olt pnt plt; do w_stand $w_l "$1" "$2" | sed "s/^/$w_l /"; done; } |
   awk -v A="$1" -v Z="$2" -v TF="$w_tf" -v ON="$P_ON" -v OPS="$P_OPS" -v EBV="$P_EB" -v EBE="$EBE" -v EBG="$EBG" -v GO="$P_GOPS" -v GE="$P_GEB" -v AFT="$P_AFT" -v BTW="$P_BTW" "$AWKL"'
    $1=="P"{pr[$2]=$3;hp=1;next} $1=="G"{gp=$3;hg=1;next}
    { # verbruik per uur: het verschil met de vorige stand, een gat gelijk verdeeld over de uren
      if($1 in lt){d=$3-lv[$1];k=int(($2-lt[$1])/3600+0.5);if(k<1)k=1;if(d>=0)for(j=1;j<=k;j++){h=$2-j*3600;h-=h%3600;if(h>=A&&h<Z){u[$1,h]+=d/k;s[$1]+=d/k;c[$1]++}}} lt[$1]=$2;lv[$1]=$3 }
    END{ # met zonnepanelen telt wat er van het net kwam (_orig)
      o=((c["ont"]||c["olt"])&&(s["pnt"]+s["plt"]>0)); n1=o?"ont":"nt"; n2=o?"olt":"lt"
      he=(c[n1]>=20||c[n2]>=20); hgas=(c["gas"]>=20&&s["gas"]>=0); n=split(TF,t,","); eg="";es=""
      if(hgas){ if(ON==1&&hg)eg=s["gas"]/1000*(gp*1.21+GO+(GE!=""?GE+0:tb(EBG,ly(A)))); else if(n==6)eg=s["gas"]/1000*t[3] }
      if(he){ if(ON==1&&hp){ e=0;mis=0;for(h=A;h<Z;h+=3600){i=u[n1,h]+u[n2,h];b=u["pnt",h]+u["plt",h];if(!(h in pr)){if(i+b>0)mis++;continue} e+=i/1000*allin(h,pr[h])-b/1000*((h<1798758000?allin(h,pr[h]):pr[h]*(BTW==1?1.21:1))-AFT)} if(mis<=2)es=e }
        else if(n==6)es=(s[n1]*t[1]+s[n2]*t[2]-s["pnt"]*t[4]-s["plt"]*t[5])/1000 }
      printf "%s,%s,%s,%s,%s", hgas?sprintf("%.0f",s["gas"]):"", he?sprintf("%.0f",s[n1]+s[n2]):"", he?sprintf("%.0f",s["pnt"]+s["plt"]):"", eg==""?"":sprintf("%.3f",eg), es==""?"":sprintf("%.3f",es) }')
  w_d=$(cat "$WR/druk" 2>/dev/null); [ "$4" = gisteren ] || w_d=""
  echo "$3,${w_k%%|*},$(awk -F, -v d="$3" '$1==d{print $2;exit}' "$WW" 2>/dev/null),${w_g:-,,,,},${w_k##*|},$w_d"
}
dag_tick() {   # elke ronde; maakt hooguit één dag per keer
  mkdir -p "$WR"; kloktijd || return 0; w_v=$(date +%Y%m%d)$(kc LAT "")      # een andere woonplaats: het weer opnieuw
  # druk van vandaag: de laagste meting telt, want dat is de stand met een koude ketel
  [ "$(cat "$WR/klaar" 2>/dev/null)" = "$w_v" ] && return 0
  [ "$(p_sec)" -ge 1200 ] || return 0      # eerst moeten de standen van middernacht er zijn
  [ -z "$(kc LAT "")" ] || [ "$(cat "$WR/weer" 2>/dev/null)" = "$w_v" ] || { [ $(( $(date +%s) - $(cat "$WR/weerpoging" 2>/dev/null || echo 0) )) -ge 1800 ] && { date +%s > "$WR/weerpoging"; w_weer && { echo "$w_v" > "$WR/weer"; w_vul; }; }; }
  [ -f "$WD" ] || : > "$WD"; w_i=1
  while [ $w_i -le 30 ]; do
    w_a=$(w_nul $w_i); w_y=$(date -d "@$((w_a + 43200))" +%Y%m%d)
    if ! grep -q "^$w_y," "$WD"; then w_z=$(w_nul $((w_i - 1))); w_r=$(dag_maak "$w_a" "$w_z" "$w_y" "$([ $w_i = 1 ] && echo gisteren)")
      # gaf de Toon nu even geen standen, dan niet meteen opgeven: tot zes keer opnieuw, elk kwartier
      case "$(echo "$w_r" | cut -d, -f5,6)" in ,) if [ $w_i -le 2 ]; then w_p=$(cat "$WR/leeg$w_y" 2>/dev/null || echo 0); [ "$w_p" -ge 6 ] || { [ $(( $(date +%s) - $(cat "$WR/leegt" 2>/dev/null || echo 0) )) -ge 900 ] && { echo $((w_p + 1)) > "$WR/leeg$w_y"; date +%s > "$WR/leegt"; }; return 0; }; fi ;; esac
      { cat "$WD"; echo "$w_r"; } | sort -n | tail -n 400 > "$WD.t" && mv "$WD.t" "$WD"; [ $w_i = 1 ] && { rm -f "${WR:?}/druk"; ketel_dag; }; return 0; fi
    w_i=$((w_i + 1)); done
  # alle dagen zijn er. Lukte het weer nog niet, dan blijven we dat het komende uur proberen
  { [ -z "$(kc LAT "")" ] || [ "$(cat "$WR/weer" 2>/dev/null)" = "$w_v" ]; } && echo "$w_v" > "$WR/klaar"; return 0
}
# druk_noteer DRUK: laagste van de dag
druk_noteer() { mkdir -p "$WR"; w_o=$(cat "$WR/druk" 2>/dev/null); [ -n "$w_o" ] && ! lt "$1" "$w_o" || echo "$1" > "$WR/druk"; }

# ---- 1. waarom was het duurder? ----
# Vergelijkt een dag met je gewone dag (het gemiddelde van hooguit 28 dagen ervoor) en verdeelt het verschil:
#   weer, ingestelde temperatuur, overig gasverbruik, gasprijs, stroomverbruik, stroomprijs, teruglevering.
# Hoeveel gas een graad kouder kost komt uit een rechte lijn door je eigen dagen; zonder duidelijk verband geen uitspraak
# over het weer. De delen tellen altijd precies op tot het verschil.
# geen machtsverheffen: dat zit niet in de awk van de Toon
WAWK='function q2(x){return x*x} function g18(x){return x<18?18-x:0}
function lijn( i,q,a,b){ # gas = basis + helling * graden onder de 18
  nn=0;sx=0;sy=0;for(i=1;i<=n;i++)if(G[i]!=""&&W[i]!=""){q=g18(W[i]);nn++;X[nn]=q;Y[nn]=G[i]+0;sx+=q;sy+=G[i]} if(nn<7)return 0; mx=sx/nn;my=sy/nn;a=0;b=0;c=0;for(i=1;i<=nn;i++){a+=q2(X[i]-mx);b+=(X[i]-mx)*(Y[i]-my);c+=q2(Y[i]-my)}
  if(a/nn<1||c<=0)return 0; K=b/a;BA=my-K*mx; return (K>0&&b*b/(a*c)>=0.3) }'
uitleg() { # $1 = ymd (leeg = de laatste dag met gegevens)
  awk -F, -v D="$1" "$WAWK"'
   $1~/^[0-9]+$/&&($5!=""||$6!="")&&(D==""||$1<=D){m++;L[m]=$0;Q[m]=$1}
   function kom(v){return v==""?"null":v}
   END{ if(!m||(D!=""&&Q[m]!=D)){printf "{\"n\":0}";exit} split(L[m],d,",")
    for(j=(m>28?m-28:1);j<m;j++){split(L[j],r,",");if((d[5]!="")!=(r[5]!="")||(d[6]!="")!=(r[6]!=""))continue;if((d[8]!="")!=(r[8]!="")||(d[9]!="")!=(r[9]!=""))continue;n++;G[n]=r[5];W[n]=r[4];I+=r[6];U+=r[7];g+=r[5];eg+=r[8];es+=r[9];if(r[3]!=""){ts+=r[3];nts++} if(r[4]!=""){tb+=r[4];ntb++}}
    printf "{\"n\":%d,\"dag\":%s,\"gas\":%s,\"in\":%s,\"uit\":%s,\"tbuiten\":%s,\"tset\":%s,\"tin\":%s", n, d[1], kom(d[5]), kom(d[6]), kom(d[7]), kom(d[4]), kom(d[3]), kom(d[2])
    geld=(d[8]!=""||d[9]!=""); printf ",\"kosten\":%s", geld?sprintf("%.2f",d[8]+d[9]):"null"
    if(n<5){printf "}";exit}
    ok=lijn(); printf ",\"helling\":%s,\"gewoon\":{\"gas\":%.0f,\"in\":%.0f,\"uit\":%.0f,\"tbuiten\":%s,\"tset\":%s", ok?sprintf("%.1f",K):"null", g/n, I/n, U/n, ntb?sprintf("%.1f",tb/ntb):"null", nts?sprintf("%.0f",ts/nts):"null"
    if(!geld){printf "}}";exit} printf ",\"kosten\":%.2f},\"delen\":{", (eg+es)/n; s=""
    if(d[8]!=""&&g>0){pa=eg/g;pd=(d[5]>0?d[8]/d[5]:pa);dg=d[5]-g/n;w=0;st=0
      if(ok&&d[4]!=""&&ntb)w=K*(g18(d[4])-mx); if(ok&&d[3]!=""&&nts>=5){st=(d[3]-ts/nts)/100;st=(st>=0.2||st<=-0.2)?K*st:0}
      x1="null";x2="null";if(ok&&d[4]!="")x1=sprintf("%.3f",w*pa);if(ok&&nts>=5)x2=sprintf("%.3f",st*pa);x3=sprintf("%.3f",(dg-w-st)*pa);x4=sprintf("%.3f",d[5]*(pd-pa));s="\"weer\":" x1 ",\"stand\":" x2 ",\"gas\":" x3 ",\"gasprijs\":" x4 }
    if(d[9]!=""&&I>0){ # estroom is min teruglevering: het deel van de prijs is wat er overblijft
      pe=(es/n)/(I/n); v=(d[6]-I/n)*pe;x1=sprintf("%.3f",v);x2=sprintf("%.3f",d[9]-es/n-v);if(s!="")s=s ",";s=s "\"stroom\":" x1 ",\"stroomprijs\":" x2 }
    printf "%s}}", s }' "$WD" 2>/dev/null
}

# ---- 2. ketelwacht ----
# ketel_kijk: regels 'id|staat|tekst' met staat ok, leert, let (er is iets) of nvt (niet te meten op deze Toon)
ketel_kijk() {
  awk -F, "$WAWK"'
   $1~/^[0-9]+$/{m++;L[m]=$0} function med(a,k, i,j,t){for(i=2;i<=k;i++){t=a[i];for(j=i-1;j>=1&&a[j]>t;j--)a[j+1]=a[j];a[j+1]=t}return a[int((k+1)/2)]} function k1(x, s){s=sprintf("%.1f",x);sub(/\./,",",s);return s}
   END{ # a. aan en uit blijven gaan
    for(i=(m>21?m-20:1);i<=m;i++){split(L[i],r,",");if(r[10]!="")md++;br+=r[10];if(r[10]>=60){k++;S[k]=r[11]/(r[10]/60)}}
    if(md>=3&&br==0)print "aan|nvt|Deze Toon ziet je ketel niet branden. Hangt de ketel aan een andere thermostaat, dan kan de Toon hem niet bewaken.";
    else if(k<10)printf "aan|leert|Hoe vaak de ketel aanspringt: nog aan het leren (%d van de 10 stookdagen).\n", k;
    else{for(i=1;i<=k-3;i++)R[i]=S[i];g=med(R,k-3);n3=(S[k]+S[k-1]+S[k-2])/3;if(n3>=6&&n3>=1.6*g)printf "aan|let|De ketel springt vaker aan: %s keer per stookuur, gewoon is %s. Dat kost gas en slijt. Vaak helpt een lagere aanvoertemperatuur, of radiatoren verder open.\n",k1(n3),k1(g);else printf "aan|ok|De ketel springt %s keer per stookuur aan, net als anders.\n",k1(n3)}
    # b. druk: alleen de dagen na de laatste keer bijvullen
    vo="";q=0;bij=0;for(i=(m>60?m-59:1);i<=m;i++){split(L[i],r,",");if(r[13]==""||r[13]+0<=0)continue;if(vo!=""&&r[13]-vo>=0.25){bij++;q=0}q++;DX[q]=i;DY[q]=r[13]+0;vo=r[13]+0}
    if(!vo)print "druk|nvt|De CV-druk is op deze Toon niet te lezen.";
    else if(bij>=2)printf "druk|let|Er is de afgelopen twee maanden %d keer water bijgevuld. Er lekt ergens iets, of het expansievat is leeg. Laat ernaar kijken.\n",bij;
    else if(q<7)printf "druk|leert|CV-druk %s bar. Hoe snel hij zakt: nog aan het leren (%d van de 7 dagen).\n",k1(vo),q;
    else{sx=0;sy=0;for(i=1;i<=q;i++){sx+=DX[i];sy+=DY[i]}a=0;b=0;for(i=1;i<=q;i++){a+=q2(DX[i]-sx/q);b+=(DX[i]-sx/q)*(DY[i]-sy/q)}h=b/a;if(h<=-0.008&&(vo-1)/-h<=30)printf "druk|let|De CV-druk zakt langzaam: nu %s bar. Over ongeveer %d dagen is hij onder de 1 bar. Vul op tijd bij.\n",k1(vo),(vo-1)/-h<1?1:int((vo-1)/-h+0.5);else printf "druk|ok|De CV-druk is %s bar en blijft stabiel.\n",k1(vo)}
    # c. meer gas dan het weer verklaart, vijf dagen achter elkaar
    n=0;for(i=(m>33?m-32:1);i<=m-5;i++){split(L[i],r,",");n++;G[n]=r[5];W[n]=r[4]} ok=lijn();f=0;t=0;vp=0;if(ok)for(i=m-4;i<=m;i++){split(L[i],r,",");if(r[5]==""||r[4]=="")break;v=BA+K*g18(r[4]);if(v<=0)break;f++;if(r[5]>v*1.1)t++;vp+=r[5]/v}
    if(!ok||f<5)print "gas|leert|Gasverbruik bij dit weer: nog aan het leren. Daarvoor zijn twee weken nodig met wat verschil in weer, en je woonplaats.";
    else if(t==5&&vp/5>=1.25)printf "gas|let|Je verbruikt al vijf dagen %d%% meer gas dan bij dit weer gewoon is. Staat er iets open, of heeft de ketel onderhoud nodig?\n",(vp/5-1)*100+0.5;
    else printf "gas|ok|Je gasverbruik past bij het weer (%+d%%).\n",(vp/5-1)*100+(vp/5>=1?0.5:-0.5) }' "$WD" 2>/dev/null
}
# ketel_nu: gaat het op dit moment mis? Uit het klimaatlog (elke minuut een regel). Leeg = niets aan de hand
ketel_nu() {
  w_z=$(awk -F, '$10!=""{s+=$10} END{print s+0}' "$WD" 2>/dev/null)
  tail -n 95 "$KCLIM" 2>/dev/null | awk -F, -v z="${w_z:-0}" -v nu="$(date +%s)" '{n++;t[n]=$1;T[n]=$2;S[n]=$3;B[n]=$4+0;M[n]=$5+0} END{
    if(n<46||nu-t[n]>300)exit; a=(z>0);for(i=n-44;i<=n&&a;i++)if(S[i]-T[i]<50||B[i]!=0||M[i]!=0)a=0; if(a&&t[n]-t[n-44]<=4200){print "nietaan|Het is " int((S[n]-T[n])/100) " graden of meer te koud, maar de ketel slaat al drie kwartier niet aan. Kijk op het display van de ketel.";exit}
    if(n<91)exit; b=1;for(i=n-90;i<=n&&b;i++)if(B[i]!=1||S[i]-T[i]<50)b=0; if(b&&T[n]-T[n-90]<=5)print "nietwarm|De ketel brandt al anderhalf uur, maar het wordt niet warmer. Staan de radiatoren open en is er genoeg CV-druk?" }'
}
ketel_dag() { on WACHT || return 0; ketel_kijk > "$WR/ketel"; while IFS='|' read -r w_id w_st w_tx; do [ "$w_st" = let ] && cool "kw_$w_id" 604800 && send "Ketelwacht" "$w_tx" "" 3 wrench waak; done < "$WR/ketel"; return 0; }
ketel_tick() { on WACHT || return 0; w_x=$(ketel_nu); mkdir -p "$WR"; echo "$w_x" > "$WR/nu"; [ -n "$w_x" ] && cool "kn_${w_x%%|*}" 21600 && send "Ketelwacht" "${w_x#*|}" "" 4 warning waak; return 0; }
