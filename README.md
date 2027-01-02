# Toon op Afstand (PWA) – v4.0.2

Webapp voor een rooted Toon 1 of Toon 2. Draait op de Toon zelf (`/mnt/data/toon-pwa/app`, bereikbaar als `/pwa/`), en via Tailscale ook buitenshuis.

![Bedienen, grafieken, uurprijzen, slim schakelen, stekkers en meldingen](beelden/telefoon-app.jpg)

*Echte schermen, met voorbeeldgegevens.*

> Deze repository bevat sinds 30 december 2026 de versie die echt in gebruik is (v3.7.0 en later). Wat hier eerder stond (v1.2.0) was verouderd en is bewaard in de branch `herstel/github-v1.2.0`.

De app is een vast onderdeel van [Uitzicht voor Toon](https://github.com/iTzaRicoo/uitzicht-toon), maar werkt ook los.

## Nieuw in 4.0.2

- **Sneller op een Toon 1.** *Stooklijn en voorverwarmen* en *Ketel en installatie* openden daar in 6 tot 9 seconden. De app stelt zijn vragen aan de ketelmodule nu tegelijk, en laat eerst zien wat hij al weet.
- Het kopieerteken in het weekprogramma gaat meteen naar *Kopieer naar*, in plaats van hetzelfde te doen als het potlood.

## Nieuw in 4.0.1

- **Na een update zie je meteen de nieuwe app.** De Toon vertelt een browser niet hoe lang hij een bladzijde mag bewaren; daardoor kon een telefoon na een update nog dagen de oude app laten zien. De app vraagt het nu altijd na, en laadt zichzelf één keer opnieuw als op de Toon een andere versie staat (niet als je ergens mee bezig bent).
- Lange titels lopen op een smalle telefoon niet meer over de terugpijl, en het teken voor kopiëren en voor aan/uit is overal te zien.

Gebruik je 4.0.0 of ouder en zie je na het bijwerken nog de oude app? Veeg hem dan één keer helemaal weg en open hem opnieuw; daarna gaat het vanzelf.

## Nieuw in 4.0.0

![Wie is er thuis, waarom zoveel, ketelwacht, meldingen en rechten](beelden/versie4.jpg)

*Echte schermen, met voorbeeldgegevens.*

- **Meldingen van de app zelf** (Menu › *Meldingen*): zonder tweede app, en per telefoon te kiezen waarover. De Toon versleutelt elke melding; Google, Apple of Mozilla bezorgt hem maar kan hem niet lezen. Nodig: *Buitenshuis*, want een browser staat dit alleen toe via https. Meldingen via ntfy blijven gewoon bestaan.
- **Wie is er thuis** (Menu): is iedereen weg, dan gaat de verwarming op Weg; komt er iemand thuis, dan loopt het programma verder. De Toon ziet aan de wifi welke telefoons er zijn, er hoeft niets op te draaien. Optioneel: alvast warm voor je gewone thuiskomst, die hij zelf leert. Sneller kan met een snelkoppeling "ik ga weg" en "ik kom eraan".
- **Waarom zoveel?** (Menu, en op het beginscherm): legt uit waarom een dag duurder was dan gewoon: het weer, de stand van de verwarming, meer gas dan het weer verklaart, de prijs of meer stroom. De bedragen tellen precies op tot het verschil.
- **Ketelwacht** (Menu): merkt dat je ketel vaker aan en uit gaat, dat de CV-druk langzaam zakt (met over hoeveel dagen bijvullen), dat hij meer gas gebruikt dan bij het weer past, niet aanslaat, of brandt zonder dat het warmer wordt.
- **Vakantie**: het huis is warm als je terugkomt, omdat de Toon op tijd begint. De vakantiewacht waarschuwt bij lopend water of kou en stuurt elke ochtend dat alles goed is.
- **Rechten voor gezinsleden**: alles, bedienen of alleen kijken. Buitenshuis dwingt de Toon dat echt af, op de naam waarmee iemand bij Tailscale inlogt.

**Hersteld**
- De melding *goedkope stroom morgen* kwam op een echte Toon niet als er uren onder je grens waren (een eigenaardigheid van zijn BusyBox).
- Op een Toon 1 liep de klok van de app soms op Londense tijd: dagen, tijdvakken en meldingen zaten er een of twee uur naast.

**Goed om te weten**
- Thuis op je eigen wifi zijn rechten een afspraak van de app: een geroote Toon is daar altijd te bedienen door wie weet hoe.
- De ketelwacht heeft een ketel nodig die aan de Toon hangt. Hangt hij aan een andere thermostaat, dan zegt de app dat.
- Uitleg over het weer vraagt je woonplaats en ongeveer een week aan eigen dagen.
- Getest met een nagebootste Toon en huis, de rekenregels ook op een echte Toon 1 en Toon 2, en een melding via de echte bezorgdienst van Mozilla naar een echte browser. Het schakelen bij weggaan, thuiskomen en terugkeren van vakantie is nog niet op een echte verwarming beproefd.

## Nieuw in 3.9.1
Een controle van elke regel. **Bijwerken aangeraden.**
- **Temperatuurknoppen:** wie op + of − tikte voordat de app de thermostaat gelezen had, zette hem op 6 graden. Een tweede tik kon verloren gaan, en een tik vlak voor Weg of Slapen kon die stand weer ongedaan maken
- **Boost** gaat altijd terug: ook als de Toon even niet antwoordt, als je een stand vasthield, en als je de app verwijdert
- **Rookalarm:** is internet net weg, dan blijft de Toon het elke minuut proberen
- **Waterlek:** de nachtelijke controle werd sommige nachten overgeslagen
- **Terugknop** van je telefoon sluit een pagina in plaats van de app, en vraagt het als je wijzigingen nog niet opgeslagen zijn
- **Kopiëren** werkt ook thuis, zonder https. Grafieken horen altijd bij hun titel, en kleine staven zijn aan te tikken
- Geen 0,0 graden of 0,0 bar meer als er niets gemeten is; alles werkt ook met een toetsenbord

## Nieuw in 3.9.0
- **Donkere stand**, vanzelf als je telefoon donker staat
- **Op tablet en computer** staat alles in een rustige kolom in plaats van uitgerekt over het hele scherm
- **Scherm van je Toon** (Menu): met [Uitzicht](https://github.com/iTzaRicoo/uitzicht-toon) 10 of nieuwer kijk je thuis mee op de Toon, stuur je briefjes en foto's en vul je de boodschappenlijst
- Grotere raakvlakken en invulvakken, en de pagina Monitor heet nu ook bovenin zo

## Nieuw in 3.8.0
**Vijf keer zo klein.** Het hulpprogramma voor de app-diensten was 5,2 MB en is nu 14 kB (`tools/tpwa-httpd/tpwa-httpd.c`), met hetzelfde gedrag. Daardoor past de app ook op een Toon 1 die bijna vol is.

## Nieuw in 3.7.1
Minder slijtage: de tellerstand voor de Toon wordt elke minuut in het werkgeheugen bewaard en nog maar eens per kwartier op het flashgeheugen (alleen van belang als je de P1-standen aan de Toon doorgeeft).

## Nieuw in 3.7.0
**Stooklijn** (Menu › *Stooklijn en voorverwarmen*): de maximale aanvoertemperatuur van de ketel volgt de buitentemperatuur (rechte lijn door je aanvoer bij 20° en bij −10° buiten), nooit boven de maximale aanvoer die je instelt. Werkt **alleen als de Toon via OpenTherm met de ketel praat** (ketelmodule verbonden, OpenTherm-ketel, geen communicatiefout, en de ketel geeft echt gegevens door); anders kan hij niet aan en zet de app de oorspronkelijke waarde terug. Buitentemperatuur van de buitenvoeler van de ketel, anders Open-Meteo voor je locatie (op 2 decimalen).

**Slim voorverwarmen**: een warmere programmastand begint eerder, op basis van de geleerde opwarmsnelheid van je huis en de weersverwachting (kouder dan de laatste dagen = eerder beginnen).

**Zelftest en terugzetten** (Menu › *Over deze app*): de zelftest controleert op de Toon zelf, met de BusyBox van de Toon, of alles kan werken. Hij draait ook na elke update; gaat er iets wezenlijks mis, dan zet de Toon vanzelf de vorige versie terug. Met de hand terugzetten (en weer vooruit) kan ook.

**Testen tegen de echte BusyBox**: `npm run lint` controleert elk commando en elke optie tegen BusyBox 1.27.2 en curl 7.65.3 van een echte Toon 2; de shelltests draaien met alleen de applets die de Toon heeft; `test/toon-echt.sh` test nieuwe scripts op een echte Toon vóór het installeren.

**Hersteld**
- *Buitenshuis*: "curl ontbreekt op de Toon" op een Toon 2 (`command -v` bestaat niet in BusyBox 1.27.2). Ook in `update-server.sh` (firewall) en `uninstall.sh`.
- Meldingen *ketelstoring* en *ketelmodule niet verbonden* kwamen op een Toon 2 nooit: `bxt` schrijft zijn antwoord naar stderr en de bewaking gooide dat weg.
- Prijzen voor morgen: de spreiding per Toon gebruikte `cksum`, dat de Toon 2 niet heeft.

## Nieuw in 3.6.0
**Uurprijzen** (Menu › *Uurprijzen*), voor een dynamisch contract:
- prijs nu, grafiek van vandaag en morgen, goedkoopste moment voor 1 tot 4 uur, kosten per dag en je gemiddelde prijs;
- de tegel *Kosten vandaag* en de knop € in de grafieken (U en D) rekenen dan met de prijs van elk uur; M en J met de gemiddelde prijs van de laatste weken;
- energiebelasting gaat automatisch mee per jaar (2027 staat er al in). Teruglevering telt tot en met 31 december 2026 tegen de prijs van afname (salderen), daarna tegen de marktprijs, min je terugleverkosten;
- melding rond 13:30 als er morgen uren onder jouw grens of met een negatieve marktprijs zijn;
- bron: EnergyZero, reserve easyEnergy. Per uur, niet per kwartier. De Toon haalt ze hooguit een paar keer per dag op.

**Slim schakelen** (Menu › *Slim schakelen*): Z-Wave-stekkers en HomeWizard-sockets vanzelf aan
- bij teruglevering boven een aantal watt (met wachttijd, uit bij stroom van het net, minimale aan-tijd, voorrang), of
- op de N goedkoopste uren, een blok van N uur achter elkaar, of onder een prijsgrens; elk met een tijdvak.
- Een regel zet alleen uit wat hij zelf aanzette. Met de hand uitgezet: vier uur wachten. Geen meterstand: na vijf minuten uit. Na een herstart van de Toon weet hij nog wat hij aan had.

**ToonStore**: `npm run toonstore` maakt een volledig pakket (tegel + app in één). Zie `TOONSTORE.md`.

**Verder**: de app is volledig te verwijderen (Menu › *Over deze app*). `tpwa-httpd-arm` is nu met Go 1.23 gebouwd en hoort dus ook op de oude kernel van een stock Toon 1 te starten (getest in een emulator, niet op een Toon 1). Schakelaars schoven bij scrollen over de titelbalk heen; hersteld.

## Nieuw in 3.5.0
**Hersteld**
- Meldingsinstellingen uit de app golden pas na een herstart van de bewaking. Nu worden ze elke minuut opnieuw gelezen.
- Na een update bleef de oude bewaking in het geheugen draaien (na 3.3 → 3.4 dus zonder HomeWizard-geschiedenis). De installatie vervangt hem nu, en hij herstart zichzelf bij een nieuwe versie.
- De waarschuwing dat Tailscale opnieuw moet inloggen kon nooit komen (de datum werd niet gevonden in de echte statusuitvoer).
- Met `auto: true` kon de app "bijwerken" naar een oudere release. Nu alleen naar een hoger versienummer.
- Beveiliging: met een regeleinde in een parameter was de controle op het P1-adres en het ntfy-adres te omzeilen, waarna eigen opdrachten in een ingelezen instellingenbestand konden komen (alleen met token, dus vanaf het thuisnetwerk). Dicht.
- *Ketel en installatie*: `bxt` wacht nu op het antwoord (`-c … -r -w -1`), zoals Toon MQTT het op een echte Toon 2 doet.
- HomeWizard: teruglevering stond als "Zonnepanelen nu". De tegel "Verbruik nu" bij zonnepanelen heet nu wat hij is: "Direct zelf gebruikt".
- Zoeken naar HomeWizard via de Docker-proxy liep na 15 seconden af. De service worker bewaarde ook foutpagina's.
- Minder schrijven naar het flashgeheugen: actuele HomeWizard-waarden staan in RAM.

**Nieuw**
- *Kosten*: eigen prijzen (stroom, gas, teruglevering, vast), tegel *Kosten vandaag* en knop € in de grafieken. Prijzen worden zo mogelijk van de Toon overgenomen.
- *HomeWizard*: oude geschiedenis van de Toon overnemen, Energy Sockets schakelen, watermeter met grafiek, en (proef, Toon 2) de P1-standen ook aan de Toon zelf doorgeven.
- Ketelwaarden zonder Boilerstatus-app uit de OpenTherm-tabel (`printTableInfo`), en een echte ketelstoring via `hasBoilerFault`.
- Luchtvochtigheid op de Toon 2 zonder het tsc-script.
- Grafieken CV-druk, Aanvoer en Retour. Meetgeschiedenis als CSV (Menu > Meterstanden).
- Weekprogramma volgt de grenzen van het Toon-scherm: stappen van 10 minuten, blokken van minstens 30 minuten, hooguit 6 per dag, minstens 2 standen.
- Rookalarm met de hoogste ntfy-prioriteit en tot drie verzendpogingen; ook als de thermostaatdienst niet antwoordt.
- De bewaking herstart de app-diensten als poort 8099 niet meer antwoordt; de app start de bewaking als die weg is.
- *Over deze app*: processortemperatuur, belasting en wifi-signaal.

## Nieuw in 3.4.0: HomeWizard P1
Menu › *HomeWizard P1*: één schakelaar. Staat hij aan, dan negeert de app de meetadapter van de Toon helemaal: de tegels *Stroom nu*, *Stroom vandaag* en *Gas vandaag*, de *Meterstanden* en de grafieken *Stroom*, *Gas* en *Teruglevering* komen dan van de HomeWizard P1-meter. Water en temperatuur blijven van de Toon. Zonnepanelen (uit de meetadapter) worden niet meer getoond.
- **Zoeken**: de Toon doorzoekt het thuisnetwerk naar P1-meters (`http://<ip>/api`, product `HWE-P1`). Of vul het adres zelf in.
- **Testen voor aanzetten**: is het geen P1-meter of staat de *Lokale API* uit (HomeWizard Energy-app › Instellingen › Meters › P1-meter), dan zegt de app dat precies.
- **Geschiedenis**: de P1-meter bewaart zelf niets. De bewaking op de Toon leest hem elke minuut en bewaart standen per 5 minuten (2 dagen) en per uur (blijvend) in `/mnt/data/toon-pwa/hw/`. De grafieken vullen zich vanaf het aanzetten.
- **Ook buitenshuis**: de Toon haalt de gegevens op (cgi-bin/hw), dus via Tailscale werkt het gewoon en is er geen CORS-probleem.
- Weekoverzicht gebruikt dan de HomeWizard-geschiedenis; meldingen over de meetadapter vervallen, in de plaats komt één melding als de P1-meter een halfuur niet antwoordt.
- De instelling staat op de Toon, dus geldt voor alle telefoons in huis.
- Lokale API v1 (http). De nieuwere v2 (https met token via de knop op de meter) wordt nog niet gebruikt; v1 werkt op de P1-meter zolang de Lokale API aan staat.

## Nieuw in 3.3.4
- BusyBox 1.27.2 van de Toon 2 kent `od -N` en `head -c` niet. Het token werd daardoor leeg (3.3.2) of het md5 van niets (3.3.3, `d41d8cd9…`, voor iedereen bekend). Nu met `dd` + `md5sum`; zo'n token wordt bij de volgende start vervangen.
- Ook elders geen `head -c`, `tail -c` of `tr` met octale bereiken meer (berichten op het Toon-scherm, antwoorden van bxt, inittab).
- De testomgeving weigert nu `head -c`, `od -N` en gebruikt een `ps` zoals op de Toon.

## Nieuw in 3.3.2
- Processen worden via `/proc` gezocht in plaats van met `ps`: op de Toon is `ps` van procps en toont zonder opties geen argumenten (en alleen de eigen terminal). Daardoor zag de app tsc niet draaien en kon een oude app-dienst niet gestopt worden.
- Foutmeldingen van de app-diensten waren leeg op BusyBox 1.27.2 (`tr` met een bereik); nu met `sed`.

## Nieuw in 3.3.1
**App-diensten werken nu ook zonder `busybox httpd`.** De BusyBox van o.a. de Toon 2 (1.27.2) heeft geen httpd, en lighttpd op de Toon heeft geen `mod_cgi`/`mod_proxy`. Daardoor startte de dienst op poort 8099 nooit (ook niet in eerdere versies): geen Buitenshuis, geen ketelinstellingen, geen update-knop. Nu zit er een kleine eigen webserver bij (`bin/tpwa-httpd-arm`, 5,7 MB, statisch, broncode in `tools/tpwa-httpd`). Die doet alleen `GET /cgi-bin/<naam>` en verder niets. Hij wordt gebruikt als BusyBox geen httpd heeft, met controle van de sha256.
- Poort 8099 wordt in de firewall van de Toon opengezet, alleen voor het thuisnetwerk (de Toon laat standaard alleen 22 en 80 binnen). Via Tailscale is dat niet nodig.
- Een bestaande webmap blijft: staat de app nu in `/qmf/www/mob`, dan blijft het adres `/mob/`.
- `tpwa-httpd-arm` is gebouwd met Go 1.24 en draait op kernel 3.2+ (Toon 2). Voor een stock Toon 1 (kernel 2.6.36): start de workflow *tpwa-httpd* in GitHub, die bouwt hem met Go 1.23.

## Nieuw in 3.3.0
**ToonStore-apps vanuit de app.** Menu → *Apps (ToonStore)*: geïnstalleerde apps met hun versie, updates (alles in één keer selecteren), nieuwe apps installeren en apps verwijderen. De app geeft de opdracht op precies dezelfde manier als de ToonStore zelf aan het tsc-script, dus ook dezelfde controles: firmware, alleen-Toon-2, maximaal 3 tegelijk, de ToonStore zelf blijft staan. Waarschuwing bij FreeToon en ReToon (die vervangen de Toon-software). Het Toon-scherm herstart daarna één keer; de thermostaat blijft regelen.

**Overleeft firmware-updates.** De app staat nu in `/mnt/data` (dat blijft altijd). Een tegel *Op afstand* op het Toon-scherm toont een QR-code naar de app (via Tailscale als dat aan staat, anders thuis). Bij elke start van het Toon-scherm vraagt die tegel het tsc-script om alles te controleren en te herstellen.

**Meldingen instellen in de app.** Menu → *Meldingen* → *Meldingen aanzetten*: een eigen geheim ntfy-kanaal, QR-code om je telefoon te abonneren, testbericht, en per soort aan/uit. Nieuw: mogelijk waterlek ('s nachts, met ToonWater), weekoverzicht op zondagavond (gas en stroom t.o.v. vorige week), waarschuwing twee weken voor Tailscale opnieuw moet inloggen, en bij een snelle temperatuurdaling een knop *Lager zetten* in de melding (via Tailscale, zonder token in de melding).

**Verder**
- *Logboek*: verstuurde meldingen, updates, Tailscale, ToonStore-installaties; te kopiëren voor hulp op het forum.
- *Gezinsleden*: uitleg en QR-code om iemand anders toegang te geven via Tailscale.
- *Snelkoppelingen*: adressen voor Siri/Opdrachten, Google Assistant of NFC (thuis, of overal via Tailscale).
- Tailscale werkt zichzelf dagelijks bij (zelfde versiekeuze als bij installeren, geen nieuwe login).
- Boost start alleen als de bewaking draait (anders zou hij nooit terugzetten); de app start de bewaking zo nodig zelf.
- Ketelfout (`errorFound`) zichtbaar op het beginscherm; *Over deze app* toont of bewaking en tsc draaien en wanneer de laatste back-up was.
- Fix: JSON-antwoorden van de app-diensten bleven goed als `/bin/sh` geen BusyBox is.


## Nieuw in 3.2.0
**Buitenshuis via Tailscale, op de Toon zelf.** Menu → *Buitenshuis* (of de melding op het beginscherm) → *Start*. De Toon installeert Tailscale, de gebruiker logt één keer in met Google/Apple/Microsoft, zet de Tailscale-app op zijn telefoon en krijgt een eigen link `https://toon.<naam>.ts.net/pwa/`. Die werkt thuis én onderweg, met een echt certificaat, zodat de app ook als PWA op het beginscherm kan. Geen poorten open, geen router-instellingen. Details: ENDPOINTS.md §8.

**Veiligheid**
- App-diensten (poort 8099) alleen met een geheim token. Een andere website kan geen opdrachten meer sturen.
- Poort 8099 deelt de app-map niet meer. `notify.conf` verhuist naar `/mnt/data/toon-pwa/` (buiten elke webmap).
- Updates en downloads alleen met TLS-controle (nooit meer `curl -k`). Op een Toon met verouderde certificaten wordt `cacert.pem` van de app gebruikt.
- Docker-proxy: kapotte URL's laten de server niet meer crashen, er is een optioneel wachtwoord (`AUTH_USER`/`AUTH_PASS`), en shellscripts worden niet geserveerd.

**Betrouwbaarheid**
- Elke schrijfactie (temperatuur, stand, programma, stekkers) controleert of de Toon het overnam, en meldt het als dat niet zo is.
- Duidelijke balk als de Toon niet bereikbaar is; de knoppen gaan dan uit.
- Programma bewerken waarschuwt als iemand anders het intussen heeft gewijzigd.
- Back-upbestand terugzetten (niet alleen downloaden).
- "Vandaag"-verbruik kon 1000× te hoog uitvallen (eenheid werd gegokt): nu uit de meterstanden van hcb_rrd, Wh en dm³.
- Grafieken worden bewaard (minder belasting voor een Toon 1).
- Uitleg als er geen ketelwaarden zijn.

**Nieuw**
- Boost +1° voor een uur (de Toon zet het zelf terug) en *Weg tot ik terug ben*.
- Duidelijke status: "Tijdelijk 21° tot 17:00, daarna Comfort", "Vastgehouden op Weg".
- Rookmelders: alarm (rode balk), batterij, sabotage en temperatuur. Er stond een fout in: de batterij werd nooit getoond.
- Meldingen (ntfy): rookalarm, lege rookmelderbatterij, sabotage, lage CV-druk en weggevallen meetmodule. Een afwijking bij de allereerste meting wordt nu ook gemeld.
- Over deze app: model, firmware, kernel, geheugen en opslag van de Toon.
- Diagnose: download als JSON. Daarmee kan de mock je echte Toon nabootsen (`MOCK_FIXTURES`).

> Let op: de opdracht met `curl` hieronder werkt pas als deze versie met de map `public/` op de standaardbranch `main` van de repository staat.

## Installeren op de Toon
Bijwerken vanaf een handmatige installatie (bijv. `/qmf/www/mob`): kopieer de map `public/` naar de Toon (bijv. met WinSCP naar `/tmp/tpwa`) en voer uit:
```
sh /tmp/tpwa/install.sh /tmp/tpwa
```
Of, als de release op GitHub staat, met één opdracht (als root, via SSH):
```
curl -fsSL https://raw.githubusercontent.com/iTzaRicoo/pwa/main/public/install.sh | sh
```
Dat zet de nieuwste release in `/mnt/data/toon-pwa/app`, maakt `/qmf/www/pwa` aan, installeert de tegel *Op afstand*, de opstartregel en de diensten, en herstart alleen het Toon-scherm. Een oude installatie in `/qmf/www/pwa` wordt veiliggesteld en de instellingen gaan mee. Daarna: scan de QR-code op de tegel, of open `http://<toon-ip>/pwa/`.

Na een firmware-update hoeft niets: de tegel herstelt de rest. Lukt dat niet, dan: `sh /mnt/data/toon-pwa/app/reinstall.sh`.

**ToonStore:** zie `TOONSTORE.md`. Staat het pakket daar, dan kan iedereen de app zonder SSH installeren.

Updates via GitHub: de release in `config.js` → `repo` moet de map `public/` bevatten (of alle bestanden in de hoofdmap). Zet deze versie dus eerst in `iTzaRicoo/pwa`.

**Toon 1 (weinig opslag en geheugen):** Tailscale 1.80.3 neemt ongeveer 40 MB in. Is dat te veel, zet dan `tools/workflows/tailscale-klein.yml` in `.github/workflows/` en start hem in GitHub met versie 1.80.3. De Toon pakt die kleinere build (één binary) dan vanzelf.

## Testen
```
npm test                    # endpoints, server, shellscripts, slim schakelen en ToonStore-pakket met BusyBox (nodig: busybox, curl, python3)
python3 test/qml/render.py /tmp/shots   # Toon-app renderen en QR-codes teruglezen (PySide6, OpenCV)
TPWA_HULP=... bash test/vier.test.sh    # versie 4: thuis, vakantie, kosten, ketelwacht, meldingen, rechten (zie tools/tpwa-hulp/maak.sh host)
npm run mock                # app met een gesimuleerde Toon op http://localhost:8080
node test/endpoints.test.js http://<toon-ip> --app=/pwa/            # echte Toon, alleen lezen
node test/endpoints.test.js http://<toon-ip> --app=/pwa/ --write    # ook schrijven, met terugzetten
```

## Nog niet op een echte Toon getest
Tailscale op de Toon is getest met nep-binaries in een BusyBox-omgeving, niet op een Toon. Controleer eerst op een eigen Toon 1 én Toon 2:
- of `tailscaled` start en hoeveel geheugen hij gebruikt (`ps`, `free`);
- of de inloglink verschijnt en `https://toon.….ts.net/pwa/` werkt (de eerste keer duurt het certificaat even);
- of het na een herstart vanzelf weer werkt;
- of de `bxt`-antwoorden in *Ketel en installatie* worden herkend;
- of het Toon-scherm een programmawijziging zonder herstart overneemt;
- of de tegel *Op afstand* verschijnt (tegel toevoegen) en of `external-toonopafstand` via tsc werkt;
- of lighttpd de symlink `/qmf/www/pwa` volgt (standaard wel);
- of de stroomprijzen binnenkomen (Menu › *Uurprijzen*) en een regel bij *Slim schakelen* op tijd schakelt;
- of het ToonStore-pakket via tsc installeert zoals in `test/toonstore.test.sh`;
- of installeren/bijwerken via *Apps (ToonStore)* hetzelfde loopt als in de ToonStore zelf.
