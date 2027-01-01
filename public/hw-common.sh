# Gedeeld door cgi-bin/hw en toon-monitor.sh: HomeWizard (lokale API v1: P1-meter, watermeter, sockets).
# Instellingen: $DATA/hw.conf     HW_ON=0|1  HW_IP=adres P1-meter  HW_INJ=0|1 (ook doorgeven aan de Toon zelf)
#               $DATA/hw-devs.csv ip,producttype,naam   (sockets HWE-SKT, watermeter HWE-WTR; nooit als shell ingelezen)
# Geschiedenis in $DATA/hw/ (blijft bij firmware-updates); werkkopie van de fijne gegevens in RAM ($HWR):
#   5min.csv      epoch,t1,t2,e1,e2,gas,w  (laatste 2 dagen; t1/t2/e1/e2 in Wh, gas in dm³, w in watt)
#   hour.csv      zelfde kolommen, één regel per uur (op het hele uur), blijft bewaard
#   day0          datum t1 t2 e1 e2 gas  (stand bij het begin van vandaag, voor dagverbruik)
#   water5.csv    epoch,liter,liter per minuut (laagste in die 5 minuten)     waterhour.csv  epoch,liter,lpm
# Tarief: bij Nederlandse meters is tarief 1 = laag (dal) en tarief 2 = normaal; de Toon noemt die lt en nt.
HWD="$DATA/hw"; HWC="$DATA/hw.conf"; HWL="$DATA/hw-devs.csv"; HWR="${TPWA_RUN:-/tmp}/tpwa-hw"
hw_conf() { HW_ON=0; HW_IP=""; HW_INJ=0; [ -f "$HWC" ] && . "$HWC"; HW_IP=$(printf '%s' "$HW_IP" | tr -cd 'A-Za-z0-9.:-'); }
# hw_get pad: GET op de P1-meter (alleen v1, http; v2 vraagt https en een token van de knop)
hw_get() { curl -s -m "${2:-4}" "http://$HW_IP$1"; }
# getal uit platte JSON halen; voor gas ook "external":[{"type":"gas_meter",...,"value":x}] (nieuwere firmware)
hw_num() { printf '%s' "$1" | tr ',{}[]' '\n\n\n\n\n' | sed -n "s/^ *\"$2\" *: *\(-\{0,1\}[0-9][0-9.]*\).*/\1/p" | head -n 1; }
hw_gas() {
  G=$(hw_num "$1" total_gas_m3)
  [ -n "$G" ] || G=$(printf '%s' "$1" | tr ',{}[]' '\n\n\n\n\n' | awk '/"type" *: *"gas_meter"/{g=1} g&&/"value" *:/{sub(/.*: */,"");print;exit}')
  printf '%s' "$G"
}
# hw_line JSON -> "epoch,t1,t2,e1,e2,gas,w" (Wh/dm³ als gehele getallen); leeg als er geen stroomstand is
hw_line() {
  T1=$(hw_num "$1" total_power_import_t1_kwh); T2=$(hw_num "$1" total_power_import_t2_kwh)
  [ -n "$T1$T2" ] || { T1=$(hw_num "$1" total_power_import_kwh); T2=0; }
  [ -n "$T1" ] || return 1
  E1=$(hw_num "$1" total_power_export_t1_kwh); E2=$(hw_num "$1" total_power_export_t2_kwh); W=$(hw_num "$1" active_power_w)
  awk -v t="$(date +%s)" -v a="$T1" -v b="${T2:-0}" -v c="${E1:-0}" -v d="${E2:-0}" -v g="$(hw_gas "$1")" -v w="${W:-0}" \
    'BEGIN{printf "%d,%.0f,%.0f,%.0f,%.0f,%s,%.0f\n", t, a*1000, b*1000, c*1000, d*1000, (g==""?"":sprintf("%.0f",g*1000)), w}'
}
# boost_terug ADRES SETPOINT PROGRAMMA STAND: terug naar hoe het voor de Boost was. 0 = de Toon nam het aan.
# Programma 1 of 2: het programma weer laten lopen; 8: de stand weer vasthouden; anders de temperatuur van toen.
boost_terug() {
  case "$4" in 0|1|2|3) bt_s=$4 ;; *) bt_s="" ;; esac
  case "$3:$bt_s" in 1:*|2:*) bt_q="changeSchemeState&state=1&temperatureState=${bt_s:-1}" ;; 8:?) bt_q="changeSchemeState&state=8&temperatureState=$bt_s" ;; *) bt_q="setSetpoint&Setpoint=$2" ;; esac
  curl -s -m 8 "$1/happ_thermstat?action=$bt_q" | grep -q '"result" *: *"ok"'
}
# hw_dev TYPE -> adres van het eerste ingestelde apparaat van dat type
hw_dev() { [ -f "$HWL" ] && awk -F, -v t="$1" '$2==t{print $1;f=1;exit} END{exit !f}' "$HWL"; }

# hw_inject REGEL: de P1-standen doorgeven aan de meterketen van de Toon zelf (happ_pwrusage en hcb_rrd),
# zoals de app Toon MQTT (ToonSoftwareCollective, 1.2.5) dat op Toon 2 doet: een BoxTalk-notify op de
# bestaande meterobjecten. Dan tonen ook het Toon-scherm en de eigen grafieken van de Toon de P1-meter.
# Tellers mogen nooit teruglopen; daarom de laatste waarde bewaren en lagere waarden overslaan.
HBXT=${BXT_BIN:-/qmf/bin/bxt}; [ -x "$HBXT" ] || HBXT=/HCBv2/bin/bxt
hw_ntf() { "$HBXT" -N -u "$1" -s "$2" -a "$3" -v "$4" -w 0 -c >/dev/null 2>&1; }
hw_inject() {
  [ -x "$HBXT" ] || return 1
  IFS=, read -r _t a b c d g w <<E
$1
E
  P=$(cat "$HWR/injected" 2>/dev/null || cat "$HWD/injected" 2>/dev/null); [ -n "$P" ] || P="0 0 0 0 0"
  echo "$P $a $b $c $d ${g:-0}" | awk '{exit !($6>=$1&&$7>=$2&&$8>=$3&&$9>=$4&&($10==0||$10>=$5))}' || return 2
  if [ "$w" -ge 0 ]; then I=$w; O=0; else I=0; O=$(( -w )); fi
  hw_ntf 063e990e-b2e1-48a0-8c77-6d0b8c8cd098 ElectricityFlowMeter CurrentElectricityFlow "$I" || return 1
  hw_ntf ce64d6ee-cb30-405f-ae14-337abcf9ffd9 ElectricityFlowMeter CurrentElectricityFlow "$O"
  hw_ntf 22e94ca9-35bf-443c-aa45-ed540403a53a ElectricityQuantityMeter CurrentElectricityQuantity "$a"
  hw_ntf 063e990e-b2e1-48a0-8c77-6d0b8c8cd098 ElectricityQuantityMeter CurrentElectricityQuantity "$b"
  hw_ntf 695e3d86-9797-44f1-bf1e-1e30fcf58e58 ElectricityQuantityMeter CurrentElectricityQuantity "$c"
  hw_ntf ce64d6ee-cb30-405f-ae14-337abcf9ffd9 ElectricityQuantityMeter CurrentElectricityQuantity "$d"
  [ -n "$g" ] && hw_ntf f925ac94-fa10-488e-a902-7d880ca205cc GasQuantityMeter CurrentGasQuantity "$g"
  # elke minuut in RAM, hooguit eens per kwartier naar flash (na een herstart is de stand van een kwartier geleden goed genoeg als ondergrens)
  echo "$a $b $c $d ${g:-0}" > "$HWR/injected.t" && mv "$HWR/injected.t" "$HWR/injected"
  L=$(cat "$HWR/injected.op" 2>/dev/null); N=$(date +%s); [ -f "$HWD/injected" ] && [ $(( N - ${L:-0} )) -lt 900 ] && [ "$N" -ge "${L:-0}" ] || { cp "$HWR/injected" "$HWD/injected.t" && mv "$HWD/injected.t" "$HWD/injected" && echo "$N" > "$HWR/injected.op"; }
  return 0
}
hw_inject_stop() { [ -x "$HBXT" ] && for u in 063e990e-b2e1-48a0-8c77-6d0b8c8cd098 ce64d6ee-cb30-405f-ae14-337abcf9ffd9; do hw_ntf $u ElectricityFlowMeter CurrentElectricityFlow 0; done; return 0; }
