# Toon lokale API: endpoints voor Toon op Afstand

Alles hieronder werkt op een **rooted** Toon 1 (qb2) en Toon 2 (nxt) met de originele Eneco-software. De webserver is lighttpd op poort 80 (en 10080). Hij geeft verzoeken via `mod_hcb_web` door aan de HCBv2-processen. Er is geen login. Antwoorden zijn JSON met `Content-Type: text/javascript`, en getallen komen meestal als tekst (`"1950"`).

**Status**
- **bevestigd**: getest op een echte Toon, door een open-sourceproject dat het in productie gebruikt (bron erbij).
- **gebruikt**: komt voor in werkende code van anderen, maar is niet apart gedocumenteerd.
- **verkenning**: de naam staat in de software van de Toon, maar de parameters zijn niet bekend. In de app is dit alleen een leestest in Diagnose.

Temperaturen zijn in honderdsten van een graad (`1950` = 19,5 °C), tenzij anders vermeld.

---

## 1. happ_thermstat (thermostaat)

| Endpoint | Doet | Status en bron |
|---|---|---|
| `GET /happ_thermstat?action=getThermostatInfo` | Velden: `currentTemp`, `currentSetpoint`, `currentInternalBoilerSetpoint`, `programState`, `activeState`, `nextProgram`, `nextState`, `nextTime` (unix), `nextSetpoint`, `randomConfigId`, `errorFound` (255 = geen fout), `burnerInfo` (0 uit, 1 CV, 2 warm water, 3 voorverwarmen), `otCommError`, `currentModulationLevel` | bevestigd: Home Assistant toon_climate, ToonStore-apps |
| `GET /happ_thermstat?action=setSetpoint&Setpoint=2050` | Tijdelijke temperatuur, 600–3000 | bevestigd: toon_climate, Domoticz, Node-RED |
| `GET /happ_thermstat?action=roomSetpoint&Setpoint=2050` | Hetzelfde, zoals de mobiele TSC-site het noemt | bevestigd: TSC mobile, toonforum.nl |
| `GET /happ_thermstat?action=changeSchemeState&state=S[&temperatureState=P]` | S: `0` programma uit, `1` programma aan, `2` stand P tot het volgende programmablok, `8` stand P vasthouden. P: `0` comfort, `1` thuis, `2` slapen, `3` weg, `4` vakantie | bevestigd: toon_climate, FreeToon (alleen met beide parameters wordt de stand echt gezet) |
| `GET /happ_thermstat?action=getStateValue&stateId=N` | `{"stateValue":"1850"}` | gebruikt: FreeToon (boxtalk.c) |
| `GET /happ_thermstat?action=updateStateValue&stateId=N&newValue=1850` | Temperatuur van een stand wijzigen | gebruikt: FreeToon. De app leest daarna terug en valt zo nodig terug op `setObjectConfig` |
| `GET /happ_thermstat?action=GetHolidays` | `{"result":"ok","entry":[{"startTimeT","endTimeT","entryId"}]}` | bevestigd: ha-toon-program (getest 18-10-2026) |
| `GET /happ_thermstat?action=SetHoliday&startTimeT=…&endTimeT=…&setpoint=1200[&entryId=…]` | Vakantie plannen of wijzigen. `setpoint` wordt de temperatuur van stand 4. De Toon kent één vakantie tegelijk | bevestigd: ha-toon-program |
| `GET /happ_thermstat?action=RemoveHoliday&entryId=…` | Vakantie verwijderen. Stand 4 wordt niet teruggezet | bevestigd: ha-toon-program |
| `GET /happ_thermstat?action=printTableInfo` | OpenTherm-tabel, geen geldige JSON: `{'dataId':'18','value0':'01','value1':'9a','updated':'5'}`. Alleen `updated` > 0 is echt door de ketel gemeld. Id 18 druk, 25 aanvoer, 28 retour, 26 warm water, 19 tapstroom, 27 buiten, 33 rookgas (s16), 116/119 starts, 120/121/123 uren (65535 = niet ondersteund). f8.8 = (value0×256+value1)/256 | bevestigd: Toon MQTT 1.2.5 |
| `getWeeklyList`, `getActiveNext`, `GetSchemeState`, `GetDhwSettings`, `SetDhwSettings`, `updateDhwValue`, `GetHeatingHistory`, `getEdge2Stats`, `SetBoilerOnOff`, `TestBoilerEvent`, `debugOT` | Namen van webfuncties in `happ_thermstat` (gedecompileerd, 2017). Parameters onbekend; `updateDhwValue` gaf "ok" zonder effect | verkenning: forum.domoticz.com t=20807, domoticaforum.eu |

Actienamen zijn hoofdlettergevoelig: `getHolidays` geeft "no handler".

`burnerInfo`: 0 uit, 1 verwarmen, 2 warm water, 3 voorverwarmen, 4 storing. `errorFound` is 255 als er niets is, maar kan dat ook bij een storing zijn; `hasBoilerFault` uit de dataset (zie `GetDataSet`) is betrouwbaarder. Bron: cyberjunky app-toon, toonsim.

## 2. hcb_config (configuratieobjecten)

| Endpoint | Doet | Status en bron |
|---|---|---|
| `GET /hcb_config?action=getObjectConfigTree&package=happ_thermstat&internalAddress=thermostatStates` | Temperaturen per stand: `states[0].state[] = {id, tempValue, dhw}` | bevestigd |
| `GET /hcb_config?action=getObjectConfigTree&package=happ_thermstat&internalAddress=thermostatProgram` | Weekprogramma. Elke waarde is een lijst met één element. `schedule[0].entry[]` bevat `weekly_recurring`-blokken (`startDayOfWeek` 0 = zondag, `startHour`, `startMin`, `targetState`, `end…`) en eventueel één `holiday`-blok | bevestigd: ha-toon-program |
| `GET /hcb_config?action=setObjectConfig&config=<XML, URL-gecodeerd met %20>` | Een heel configuratieobject vervangen | bevestigd: ha-toon-program |

Regels voor `setObjectConfig` (ha-toon-program, getest):
- De parameter heet `config` met kleine c. `Config` geeft "No config in message!".
- De XML moet beginnen met `<Config>`. Zonder dat zegt de Toon "ok" en doet hij niets. **Lees altijd terug.**
- De `uuid` van het object is verplicht en verschilt per Toon: eerst lezen.
- Het object wordt helemaal vervangen. Stuur elk veld mee dat je hebt gelezen, ook het vakantieblok en velden als `statesSaved`.
- Zet `type` zowel als attribuut als als element: `<entry type="weekly_recurring"><type>weekly_recurring</type>…`.
- Een volledig programma is ongeveer 3,3 KB. Dat past in een GET. POST is niet getest; de app probeert het alleen als terugval.

| `GET /hcb_config?action=getLocale` | `{"result":"ok","locale":"nl_NL","timezone":"Europe/Amsterdam"}` | bevestigd: TSC mobile, toonsim |

Grenzen van het weekprogramma op het Toon-scherm: stappen van 10 minuten, minstens 30 minuten per blok, hooguit 6 schakelpunten per dag, minstens 2 standen (bron: cyberjunky app-toon).

## 3. happ_pwrusage (verbruik nu)

| Endpoint | Doet | Status en bron |
|---|---|---|
| `GET /happ_pwrusage?action=GetCurrentUsage` | `powerUsage` {`value` W, `avgValue`, `meterReading`, `meterReadingLow`, `dayUsage`, `dayLowUsage`, `isSmart`}, `powerProduction` {…}, `gasUsage` {`value`, `meterReading`, `dayUsage`} | bevestigd: TSC mobile, toon_smartmeter |

## 4. hdrv_zwave (meetmodule, slimme stekkers, rookmelders)

| Endpoint | Doet | Status en bron |
|---|---|---|
| `GET /hdrv_zwave?action=getDevices.json` | Alle Z-Wave-apparaten op sleutel `dev_N` / `dev_N.M`. Rookmelder (`FGSD002`): `AlarmStatus` (`clear`/`alarm`/`testalarm`), `CurrentBatteryLevel`, `TamperingDetected`, `CurrentTemperature`, `IsConnected` (bron: TSC mobile). Meetmodule: `HAE_METER_v2/v3/v4_*`, of typen als `gas`, `elec_delivered_nt/lt` en `elec_received_nt/lt` met `CurrentElectricityFlow`/`Quantity` en `CurrentGasQuantity`. Stekkers hebben `TargetStatus`; rookmelders zijn type `FGSD002` | bevestigd: toon_smartmeter, TSC mobile |
| `GET /hdrv_zwave?action=basicCommand&uuid=<uuid>&state=0\|1` | Stekker aan of uit | bevestigd: TSC mobile, domoticaforum.eu |
| `POST /hdrv_zwave` met `action=basicCommand&nodeID=<node>&state=0\|1` | Hetzelfde, per node | bevestigd: toon_smartmeter |
| `GET /hdrv_zwave?action=GetBasic&waitForReponse=0&timeout=120&uuid=<uuid>` | Status opnieuw opvragen na schakelen (`TargetStatus` loopt anders achter) | bevestigd: TSC mobile, toon_smartmeter |

## 5. hcb_rrd (historie)

`GET /hcb_rrd?action=getRrdData&loggerName=L&rra=R&readableTime=0|1&nullForNaN=1&from=F[&to=T][&samples=N]`
- `from`/`to`: unix-seconden of `dd-mm-jjjj uu:mm`.
- `readableTime=1` geeft sleutels als `"20-12-2026 10:00:00"`, `0` geeft unix-tijden.
- Een bak krijgt de tijd van zijn **einde**. Dagbakken lopen van 00:00 tot 00:00 UTC.
- Een onbekende logger geeft `{"result":"error","error":"unknown logger"}`. De lijst van loggers staat op de Toon in `/HCBv2/config/config_hcb_rrd.xml`.
- `getRrdData.csv` geeft hetzelfde als CSV. `setRrdData&samples={…}` schrijft waarden (ToonStore-apps gebruiken dit voor zon en water).

| Logger | RRA's | Eenheid |
|---|---|---|
| `elec_quantity_nt`, `elec_quantity_lt` | `5yrhours`, `10yrdays` | Wh (tellerstand) |
| `elec_quantity_nt_produ`, `elec_quantity_lt_produ` | `5yrhours`, `10yrdays` | Wh |
| `gas_quantity` | `5yrhours`, `10yrdays` | dm³ |
| `elec_flow`, `elec_produ_flow`, `elec_solar_flow`, `gas_flow` | `5min` | W, dm³/u |
| `elec_solar_quantity` | `5yrhours`, `10yrdays` | Wh (Solar Panel-app) |
| `water_quantity`, `water_flow` | `10yrhours`, `5min` | L, L/min (ToonWater-app) |
| `thermstat_realTemps`, `thermstat_setpoint` | `30days` (per minuut) | °C |
| `thermstat_boilerTemp`, `thermstat_boilerRetTemp`, `thermstat_boilerSetpoint`, `thermstat_boilerChPressure` | `30days` | °C, bar. Na sommige firmware-updates ontbreken ze (domoticaforum.eu p=99843) |
| `boiler_burner_minutes` | `5yrhours` | minuten (teller) |

Bron: TSC mobile (mobile.js), Boilerstatus-app, FreeToon `docs/ENECO-INVENTORY.md`, domoticaforum.eu.

Aanvulling op de loggers (bron: cyberjunky app-toon, toonsim, Solar Panel, ToonWater):

- `elec_quantity_nt`/`_lt` is het **huisverbruik**; met zonnepanelen telt daar de zelf gebruikte zonnestroom in mee. Wat van het net kwam staat in `elec_quantity_nt_orig`/`_lt_orig`.
- `gas_delivered` met rra `5minweek`: gasmeter per 5 minuten, een week terug (`gas_flow` is op veel Toons leeg).
- `thermstat_boilerBurnerHours` (`30days`): urenteller van de ketel. `thermstat_programState`, `thermstat_boilerOpMode`: per minuut.
- `getRrdData.csv`: hetzelfde als CSV. `setRrdData&loggerName=…&rra=…&samples={"<epoch>":<waarde>}` schrijft historie; de app gebruikt dat niet.
- Zonder `from` geeft de Toon het hele bestand terug: altijd `from` meegeven.

## 6. Bestanden van ToonStore-apps (in `/qmf/www`)

| URL | Van | Inhoud |
|---|---|---|
| `/tsc/sensors` | tsc-script (Toon 2) | `{"temperature","humidity","tvoc","eco2","intensity"}` |
| `/boilerstatus/boilervalues.txt` | Boilerstatus-app | `boilerSetpoint`, `roomTempSetpoint`, `boilerPressure`, `roomTemp`, `boilerOutTemp`, `boilerInTemp`, `boilerModulationLevel`, `dataStale` |
| `/water.html`, `/solar.html`, `/temperature.html` | ToonWater, Solar Panel, ToonTemp | gegevens voor de mobiele site |
| `/mobile/` | TSC mobile web | de mobiele site van ToonSoftwareCollective |

## 7. App-diensten op poort 8099 (van deze app, niet van Eneco)

Webserver: `busybox httpd` als BusyBox die heeft, anders `tpwa-httpd` (eigen, `tools/tpwa-httpd`). Bevestigd op een Toon 2 (firmware met BusyBox 1.27.2): geen `httpd`, `nc` alleen als client, lighttpd 1.4.35 met alleen `mod_access`, `mod_accesslog`, `mod_auth`, `mod_compress`, `mod_dirlisting`, `mod_hcb_web`, `mod_indexfile`, `mod_staticfile`. De firewall (keten `HCB-INPUT`) laat van buiten alleen tcp 22 en 80 toe; `lo`, `tap+` en `tun+` mogen alles. `update-server.sh` voegt daarom `ACCEPT` voor poort 8099 toe vanaf 192.168.0.0/16, 10.0.0.0/8 en 172.16.0.0/12.

`update-server.sh` start BusyBox httpd op poort 8099 met alleen een `cgi-bin`-map (niet de app-map). Elke aanroep heeft `tok=<token>` nodig. Het token staat in `/mnt/data/toon-pwa/token`; de app leest het via `tpwa.token` op dezelfde website. Een andere website kan dat bestand niet lezen, dus ook geen opdrachten sturen (bescherming tegen CSRF). Stuurt de browser een `Referer` of `Origin` mee, dan moet die bij de Toon, `localhost` of `*.ts.net` horen.

Let op: het token beschermt tegen andere websites, niet tegen andere apparaten op je wifi. Die kunnen het bestand gewoon ophalen, net zoals ze de Toon-API zelf al zonder wachtwoord kunnen gebruiken.

### cgi-bin/bxt: BoxTalk-instellingen zonder eigen URL, en Boost

Sommige instellingen bestaan alleen als BoxTalk-actie (zoals qt-gui ze stuurt). Op de Toon kan dat met `/qmf/bin/bxt -d :<app> -s <service> -n <actie> -a <arg> -v <waarde>`. De CGI voert alleen deze opdrachten uit, met een tijdslimiet van 10 seconden:

| `op=` | Doet | Status en bron |
|---|---|---|
| `GetTempOffset` | `<offset>-1.0</offset><measuredTemp>2265</measuredTemp>` | gebruikt: FreeToon (zelfde aanroep als qt-gui) |
| `AdjustTempOffset&offset=-1.0` | temperatuurcorrectie, −6,0 tot +6,0 | gebruikt: FreeToon |
| `SetPreheating&enable=0\|1` | voorverwarmen | gebruikt: FreeToon |
| `GetDhwSettings` / `SetDhwSettings&dhwEnabled=0\|1&dhwSetpoint=30..65` | warm water | bevestigd: TheHogNL (domoticaforum.eu) |
| `GetChSettings` / `SetChSettings&heatingType=3\|0&maxHeaterTemp=6..90&maxHeatingRate=1..8` | installatie: 3 = Standaard (90°, 3°/u), 0 = Handmatig | gebruikt: FreeToon |
| `GetDataSet&name=thermostatInfo` | gegevens van het Toon-scherm: `hasBoilerFault`, `boilerModuleConnected`, `haveOTBoiler`, `preheating`, `errorFound`, … | bevestigd: cyberjunky app-toon, toonsim |
| `GetDataSet&name=billingInfo\|powerUsage\|gasUsage` | tarieven (`<info><type>elec</type><price>…`), verbruik en kosten van vandaag | gebruikt: tscSettings, toonsim |
| `GetDeviceInformation` | ketelmodule: type en firmware | gebruikt: cyberjunky app-toon |
| `GetKetel` | JSON met de antwoorden van de vier hierboven en hieronder (`GetTempOffset`, `GetDhwSettings`, `GetChSettings`, `GetBoilerType`), tegelijk opgehaald; `null` = geen antwoord | pagina Ketel |
| `GetBoilerType` | `<ot>`: 1 = aan/uit-ketel | gebruikt: FreeToon |
| `Notify&text=…` | bericht op het Toon-scherm (accenten blijven staan) | bevestigd: update-rooted.sh |
| `Boost&delta=50..300&min=15..240` | tijdelijk warmer; `toon-monitor.sh` zet het na afloop terug, ook als de app dicht is | van deze app |
| `BoostStatus`, `BoostStop` | stand opvragen, eerder stoppen | van deze app |
| `ping` | test | — |

Bewust niet: `RequestReboot`, firmware, de Eneco-cloud (`hcb_bxtproxy`), tarieven (`happ_pwrusage BaseData`), `SetBoilerType`.

Opties van `bxt`: lezen met `-c -d :happ_thermstat -s <dienst> -n <actie> -a naam -v waarde -r -w -1` (wacht op en toont het antwoord), schrijven met `-w 0`, melden aan een apparaat met `-N -u <uuid>` (bron: Toon MQTT).

### cgi-bin/ts: Tailscale en Toon-info

| `op=` | Doet |
|---|---|
| `info` | model (`toon1`/`toon2` uit opkg), firmware, kernel, processor, vrij geheugen en opslag, uptime |
| `sensors` | temperatuur, luchtvochtigheid (omgerekend naar kamertemperatuur), TVOC, eCO2 en licht uit `/sys/bus/i2c/devices/3-0043` en `3-0029`; ook zonder tsc |
| `status` | `{installed, running, phase, error, enableUrl, version, …, status: <tailscale status --json --peers=false>, serve: <tailscale serve status --json>}` |
| `install` | Tailscale downloaden, controleren, installeren en starten (op de achtergrond; volg `phase`) |
| `up`, `serve`, `relogin`, `remove` | inloggen, HTTPS-koppeling, ander account, alles verwijderen |

### cgi-bin/app: ToonStore, meldingen, logboek

| `op=` | Doet |
|---|---|
| `apps` | geïnstalleerde ToonStore-apps (symlinks in `/qmf/qml/apps` + `version.txt`), firmware (zonder bouwnummer), `nxt` (Toon 2), of tsc draait (`tsc`) en of er een opdracht klaarstaat (`busy`) |
| `repo` | `ToonRepo.xml` van `ToonSoftwareCollective/toonstore_AppRepository` (main), 1 uur bewaard in `/tmp`; de app leest `name`, `version`, `folder`, `firmwareminimum/maximum`, `toon2only`, `allowdeletion` |
| `apply&install=a-1.2,b-3&remove=c` | precies wat de ToonStore zelf doet: `/tmp/packages_to_install.txt` (`map-versie` met spaties), `/tmp/packages_to_delete.txt` (`map-0`) en `toonstore` in `/tmp/tsc.command`. Het tsc-script installeert uit de release-tarball van `ToonSoftwareCollective/<map>` naar `/qmf/qml/apps/<map>-<versie>` + symlink en herstart daarna alleen het Toon-scherm (`killall -9 qt-gui`). Weigert: tsc draait niet, er loopt al een opdracht, meer dan 3 installaties, de ToonStore verwijderen, andere tekens dan `A-Za-z0-9_` en een versie |
| `notify_get`, `notify_set`, `notify_test` | meldingsinstellingen in `/mnt/data/toon-pwa/notify.conf` (rechten 600). Elke waarde wordt streng gecontroleerd, omdat de monitor het bestand als shell inleest |
| `tarief_get`, `tarief_set&n&l&g&rn&rl&v` | prijzen in euro: stroom normaal/laag, gas, teruglevering normaal/laag, vast per dag |
| `verwijder&zeker=ja[&alles=1]` | de app van de Toon halen (`uninstall.sh`); met `alles=1` ook instellingen en geschiedenis |
| `selftest` | zelftest op de Toon (`selftest.sh json`): bestanden, `sh -n` van elk script, benodigde programma's, rekenfuncties (cgi-common en stooklijn) met de BusyBox van de Toon, app-diensten, plus waarschuwingen (bewaking, klimaatlog, inittab, webadres, thermostaat, bxt, klok, opslag, geheugen). Uitslag ook in `/mnt/data/toon-pwa/selftest.json` |
| `selftest_laatste` | de laatst bewaarde uitslag |
| `vorige` | huidige versie, bewaarde vorige versie (`/mnt/data/toon-pwa/app-vorige`) en de laatste keer terugzetten (`rollback.json`: van, naar, tijd, auto, reden) |
| `terugzetten&zeker=ja` | `rollback.sh`: wisselt `app` en `app-vorige` om (vooruit kan daarna ook), neemt `config.js` mee met `auto:false`, en start de diensten opnieuw |
| `logs` | laatste regels van `notify.log`, `tpts.log`, `toon-pwa-update.log`, installatie, herstel en `/var/log/tsc` |

Bron: `toonstore` (`toonstore.js`, `ToonstoreScreen.qml`), `tscSettings/tsc` (`toonstore`- en `external-<app>`-opdrachten), `update-rooted.sh` (`installToonStoreApps`).

### cgi-bin/hw: HomeWizard P1-meter

| `op=` | Doet |
|---|---|
| `get` | `{on, ip, history}` (aantal opgeslagen uren) |
| `set&on=0\|1&ip=…` | bij aanzetten eerst `GET http://<ip>/api` (`product_type` = `HWE-P1`) en `GET /api/v1/data` (lokale API aan?) |
| `scan` | `/api` op alle adressen van het eigen /24-netwerk, 32 tegelijk, 2 s per adres |
| `usage` | zelfde vorm als `happ_pwrusage GetCurrentUsage`: `meterReadingLow` = tarief 1 (laag), `meterReading` = tarief 2 (normaal), Wh en dm³; `value` uit `active_power_w` (negatief = teruglevering); gas uit `total_gas_m3` of `external[type=gas_meter].value` |
| `rrd&loggerName&rra&from` | zelfde vorm als `hcb_rrd getRrdData` voor `elec_quantity_{lt,nt}[_produ]`, `gas_quantity`, `elec_produ_flow`, `elec_flow`; vakken met hun eindtijd, dagen op 00:00 UTC, het lopende vak met de stand van nu. Andere `elec_*`/`gas_*` loggers: leeg |

| `import` | dagstanden (10 jaar) en uurstanden (35 dagen) uit `hcb_rrd` overnemen; alleen als de standen op de P1-meter aansluiten |
| `inject&on=0\|1` | proef, Toon 2: P1-standen elke minuut aan de meterketen van de Toon geven (`bxt -N -u <uuid> -s ElectricityFlowMeter …`, uuid's uit Toon MQTT). Tellers mogen niet teruglopen |
| `devs`, `dev_add&ip&name`, `dev_del&ip`, `switch&ip&on` | Energy Sockets (`HWE-SKT`, `PUT /api/v1/state {"power_on":true}`) en watermeter (`HWE-WTR`, `total_liter_m3`, `active_liter_lpm`; alleen op USB-voeding) |

Volgens HomeWizard verdwijnen `total_gas_m3` en `gas_timestamp` in een latere versie; `external[]` is de vervanger. De app leest beide.

HomeWizard lokale API v1: `GET /api` (apparaatinfo), `GET /api/v1/data` (o.a. `total_power_import_t1_kwh`, `total_power_import_t2_kwh`, `total_power_export_t1_kwh`, `total_power_export_t2_kwh`, `active_power_w`, `total_gas_m3`, `gas_timestamp`, `external[]`). Aanzetten in de HomeWizard Energy-app per meter (*Lokale API*). Staat HomeWizard aan, dan stuurt de app alle `GetCurrentUsage`- en `hcb_rrd`-vragen voor `elec_*`/`gas_*` naar `cgi-bin/hw`.

### cgi-bin/slim: uurprijzen en slim schakelen

| `op=` | Doet |
|---|---|
| `prijs_get[&van=epoch]` | instellingen, energiebelasting per jaar (`ebjaar`, `gebjaar`, incl. btw), `uur{epoch: marktprijs per kWh zonder btw}` en `gas{epoch: per m³}` |
| `prijs_set&aan&opslag&eb&aftrek&btw&limiet&dag&gopslag&geb&vast` | contract opslaan (euro, komma of punt); bij aanzetten meteen ophalen. `eb`/`geb` leeg = automatisch |
| `prijs_haal` | nu ophalen (hooguit eens per minuut) |
| `regels` | regels in volgorde van voorrang, `net` (W op de meter, negatief = teruglevering), per regel `sinds`, `pauze`, `fouten` en `plan` (gekozen uren) |
| `regel_set&id&aan&soort&type&dev&name&p1..p4&mina&van&tot` | `soort` zon/goedkoop/blok/onder, `type` hw (socket-adres) of zw (uuid); zonder `id` nieuw, hooguit 10 |
| `regel_del&id`, `regel_op&id`, `regel_door&id`, `log` | verwijderen (zet het apparaat eerst uit), hogere voorrang, pauze opheffen, schakellog |

Alles erbij per kWh = marktprijs × 1,21 + opslag + energiebelasting van dat jaar. De regels zelf draaien in `toon-monitor.sh` (`slim_tick`, `prijs_tick` in `slim-common.sh`), elke minuut.

Externe bronnen: `https://public.api.energyzero.nl/public/v1/prices?energyType=ENERGY_TYPE_ELECTRICITY&date=DD-MM-JJJJ&interval=INTERVAL_HOUR` (UTC, veld `base`; gas met `ENERGY_TYPE_GAS` en `INTERVAL_DAY`) en als reserve `https://price-graph.mijn.easyenergy.com/api/prices?start=JJJJ-MM-DD&end=…&type=electricity&granularity=hour` (Nederlandse tijd, veld `price`). Beide zonder sleutel, en niet als openbare API gegarandeerd.

### cgi-bin/klimaat: stooklijn en slim voorverwarmen

| `op=` | Doet |
|---|---|
| `get` | instellingen en toestand: OpenTherm (met de vier signalen), buitentemperatuur en bron, verwachting, oorspronkelijke maximale aanvoer, toestand stooklijn en voorverwarmen, geleerde opwarmsnelheid, logboek |
| `set&lat&lon&stook&max&voet&koud&vv&vvmax` | streng gecontroleerd; locatie op 2 decimalen. `stook=1` wordt geweigerd zonder OpenTherm. Past het meteen toe |
| `ot` | OpenTherm opnieuw controleren (zonder bewaarde uitslag) |

**Stooklijn**: zet `SetChSettings maxHeaterTemp` (dezelfde instelling als op het Toon-scherm; `heatingType` en `maxHeatingRate` blijven zoals ze zijn) volgens een rechte lijn door (20° buiten, `voet`) en (−10° buiten, `koud`), nooit boven `max`. Hooguit elke 15 minuten, en alleen bij 2 graden verschil. De oorspronkelijke waarde staat in `/mnt/data/toon-pwa/stook.orig` en gaat terug bij uitzetten, bij verlies van OpenTherm, bij terugzetten naar een versie zonder stooklijn en bij verwijderen.
**Alleen met OpenTherm**, alle vier: `boilerModuleConnected=1` en `haveOTBoiler=1` (BoxTalk `GetDataSet thermostatInfo`), `otCommError=0` (`getThermostatInfo`) en minstens één regel met `updated>0` in `printTableInfo`. Een Toon op de aan/uit-aansluiting heeft `haveOTBoiler=0` (bevestigd op een echte Toon 2: daar weigert de stooklijn).
**Buitentemperatuur**: de buitenvoeler van de ketel (OpenTherm id 27, alleen als `updated>0`), anders Open-Meteo (`api.open-meteo.com/v1/forecast?latitude&longitude&current=temperature_2m&hourly=temperature_2m&forecast_hours=12`, elk uur; na een fout pas na 10 minuten opnieuw). Zonder buitentemperatuur: de ingestelde maximale aanvoer.
**Slim voorverwarmen**: als het programma loopt (`programState=1`) en de volgende stand warmer is, zet de app die temperatuur eerder (`setSetpoint`; de Toon staat dan tijdelijk tot het geplande tijdstip en gaat daarna gewoon verder). Hoeveel eerder: (verschil ÷ opwarmsnelheid) × weerfactor, hooguit `vvmax` minuten. De opwarmsnelheid komt uit het klimaatlog (vensters met een niet gehaald setpoint, en stookperiodes van de ketel of het eigen voorverwarmen van de Toon); de weerfactor is 3% per graad dat het straks kouder is dan gemiddeld de laatste dagen (0,7–1,6).

Let op: `bxt` op de Toon 2 schrijft het XML-antwoord naar **stderr**; lees dus met `2>&1`.

### cgi-bin/gezin, push, thuis, waak, vakantie (versie 4)

Alle met `tok=`. Zijn er rechten ingesteld, dan bepaalt `nodig()` in `cgi-common.sh` wat een opdracht vraagt; wat daar niet staat is alleen voor de beheerder. `sl=<sleutel>` is de sleutel van een telefoon waarop de code is ingevuld.

| Dienst | `op=` | Doet |
|---|---|---|
| `gezin` | `wie`, `get`, `set`, `code`, `vergeet` | eigen rechten, alles lezen, instellen (`aan, thuis, alg, l1..l12, r1.., n1.., code`), code invullen (vijf pogingen per kwartier), telefoon vergeten |
| `push` | `get`, `aan`, `uit`, `soort`, `test`, `lijst`, `weg` | Web Push: openbare sleutel (VAPID), telefoon aanmelden met `ep, p, a`, soorten uitzetten, proefmelding. Alleen adressen van Google, Apple, Mozilla en Microsoft |
| `thuis` | `get`, `erbij`, `weg`, `naam`, `set` | wie er is, deze telefoon toevoegen (alleen vanaf de wifi), instellen (`aan, min, vv`) |
| `thuis` | `stand&k=<eigen sleutel>&stand=weg\|onderweg\|thuis` | zonder token, voor een snelkoppeling; kan verder niets |
| `waak` | `get`, `dag&d=jjjjmmdd` | uitleg van een dag, de laatste 30 dagen, ketelwacht |
| `vakantie` | `get`, `set&warm&wacht` | warm terug en vakantiewacht; de vakantie zelf staat op de Toon (`SetHoliday`) |

**Poortwachter** (`poortwachter.sh`, `tpwa-httpd -r 80 -g gezin.csv`): alleen met rechten aan. `tailscale serve` wijst dan naar `127.0.0.1:8098`. Die leest `Tailscale-User-Login` (door Tailscale gezet; een meegestuurde wordt verwijderd), laat lezen, bedienen of alles door naar lighttpd, en geeft de scripts `TPWA_ROL` mee. Een verzoek dat niet precies herkend wordt is beheer.

**Aanwezigheid**: `tpwa-hulp wek <adressen>` stuurt elke minuut een leeg UDP-pakketje; een minuut later zegt `/proc/net/arp` (vlag `0x2`) wie er antwoordde. Weg = `changeSchemeState&state=8&temperatureState=3`, terug = `state=1`.

**dag.csv**: `ymd,tin,tset,tbuiten,gas,in,uit,egas,estroom,brand,starts,vraag,druk`, één regel per dag; de eerste keer 30 dagen terug uit `hcb_rrd` (`5yrhours`, met `from` en `to`). Buiten: Open-Meteo `daily=temperature_2m_mean`.

### cgi-bin/update

Start `update.sh` (een nieuwe release van GitHub). Antwoordt `started`, `busy` of `denied`.

## 8. Buitenshuis: Tailscale op de Toon

`tailscale.sh` installeert Tailscale op de Toon zelf.
- **userspace-networking**: geen TUN-device, geen iptables en geen DNS-wijzigingen op de Toon. Verkeer van je tailnet komt binnen in `tailscaled` en gaat via `127.0.0.1` naar lighttpd (:80) en de app-diensten (:8099).
- **`tailscale serve`** maakt `https://toon.<tailnet>.ts.net/` met een geldig certificaat: `/` → `http://127.0.0.1:80`, `/cgi-bin` → `http://127.0.0.1:8099/cgi-bin`. Daardoor werkt de app via https als echte PWA (service worker, installeren op het beginscherm), en alleen voor apparaten in jouw tailnet. Funnel (openbaar internet) wordt niet gebruikt.
- **Versiekeuze op kernel**: Tailscale 1.82 en nieuwer zijn gebouwd met Go 1.24+, dat kernel 3.2 of nieuwer nodig heeft. Een stock Toon 1 heeft kernel 2.6.36 (FreeToon `docs/TOON1-PORTING.md`) en krijgt daarom 1.80.3, de laatste met Go 1.23. Nieuwere kernels krijgen de actuele stabiele versie (`pkgs.tailscale.com/stable/?mode=json`).
- **Downloads**: alleen met TLS-controle, en met de `.sha256` van pkgs.tailscale.com. Als er een kleine eigen build in de repo staat (`.github/workflows/tailscale-klein.yml`), gaat die voor.
- **Bijwerken**: de monitor draait elke dag `tailscale.sh update` (zelfde versiekeuze, geen nieuwe login) en waarschuwt twee weken voor de key expiry (180 dagen).
- **Opstarten**: een respawn-regel `tpts:` in `/etc/inittab`; status en inloggegevens staan in `/mnt/data/toon-pwa/ts/state`. Geheugen wordt begrensd met `GOMEMLIMIT=40MiB` en `GOGC=40`.

## 9. Installatie en herstel na een firmware-update

- De app staat in `/mnt/data/toon-pwa/app` (blijft bij firmware-updates); `/qmf/www/pwa` is een symlink daarheen.
- `install.sh` haalt de nieuwste release op (of installeert uit een map), wisselt in één keer en houdt `config.js` en `notify.conf`. De versie die er stond blijft in `/mnt/data/toon-pwa/app-vorige`. Daarna draait `selftest.sh kritiek`; faalt die, dan zet `rollback.sh` automatisch de vorige versie terug en gaat `auto` uit.
- `reinstall.sh` legt alles buiten `/mnt/data` opnieuw aan (symlink, inittab `tpwa`/`tpts`, Toon-app, diensten). Het is herhaalbaar.
- De Toon-app **toonopafstand** (tegel *Op afstand* met QR-code) schrijft bij elke start van het Toon-scherm `external-toonopafstand` in `/tmp/tsc.command`; het tsc-script voert dan `toonopafstand.sh` als root uit, en dat installeert de app uit het ToonStore-pakket als die nieuwer is, roept anders `reinstall.sh` aan, of `install.sh` als de app er nog niet is. `update-rooted` laat apps in `/qmf/qml/apps` staan, dus na een firmware-update herstelt de tegel de rest zelf.

## 10. Testen

```
npm run mock                                  # PWA met een gesimuleerde Toon op http://localhost:8080
npm test                                      # lint, endpoints, server en shellscripts (BusyBox) tegen de mock
npm run lint                                  # elk commando en elke optie tegen BusyBox 1.27.2 en curl 7.65.3 van een echte Toon 2
TOON=192.168.1.10 bash test/toon-echt.sh      # nieuwe scripts vóór het installeren testen met de BusyBox van een echte Toon
python3 test/qml/render.py <map>              # Toon-app (QML) renderen en de QR-codes teruglezen (PySide6)
MOCK_FIXTURES=toon-diagnose.json npm run mock # mock met de echte antwoorden uit Diagnose > Download
node test/endpoints.test.js http://192.168.1.10 --app=/pwa/   # echte Toon, alleen lezen
node test/endpoints.test.js http://192.168.1.10 --write    # ook schrijven; elke test zet het daarna terug
```
In de app geeft **Status → Diagnose en endpointtest** dezelfde leestests op het apparaat zelf, met ruwe antwoorden om te kopiëren.

## Bronnen

- Tailscale: `go.mod` per release (Go-versie), docs over serve, userspace-networking en kleine builds; pkgs.tailscale.com
- ToonSoftwareCollective: `mobile` (mobile.js, lighttpd.conf), `tscSettings` (tsc), `boilerstatus`, `thermostatPlus`, `toonsim`, `update-rooted`, `Root-A-Toon`, plus alle 60 ToonStore-apps uit `toonstore_AppRepository`
- rickklaasboer/ha-toon-program: weekprogramma en vakantie, met testverslag `docs/superpowers/specs/2026-10-18-toon-program-design.md`
- ToonzDev/freetoon-lvgl: `lvgl_ui_recovered/src/boxtalk.c`, `schedule.c`, `docs/API.md`, `docs/ENECO-INVENTORY.md`
- cyberjunky/home-assistant-toon_climate, toon_smartmeter, toon_boilerstatus
- forum.domoticz.com t=20807 (webfuncties van happ_thermstat), t=11421
- domoticaforum.eu "Toon as a domotica controller?" (DHW via bxt, Z-Wave-stekkers), p=99843 (ontbrekende boiler-loggers), p=85380 (rrd-loggers)
- toonforum.nl d/222 (roomSetpoint, URL-overzicht van oepi-loepi), d/764 (boilervalues.txt, getDevices.json)
- Toon MQTT (ToonSoftwareCollective/toonmqtt, `daemon/main.go`): OpenTherm-tabel, `bxt`-opties, doorgeven van meterstanden
- toonsim (ToonSoftwareCollective/toonsim, `sim/devices/*.js`): datasets en acties per Toon-dienst
- cyberjunky/home-assistant-apps, `app-toon`: BoxTalk-variabelen, loggers, grenzen van het weekprogramma
- toonHomeWizard, Solar Panel, ToonWater, tscSettings, plugSchedule (ToonSoftwareCollective)
- HomeWizard: https://api-documentation.homewizard.com/docs/v1/measurement en /docs/v1/state
