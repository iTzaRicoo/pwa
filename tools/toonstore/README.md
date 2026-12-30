# Toon op Afstand

Bedien een geroote Toon met je telefoon. De app draait op de Toon zelf; er is geen server of abonnement nodig.

- thermostaat, weekprogramma, vakantie, boost
- stekkers, rookmelders, stroom, gas, water en zonnepanelen met grafieken en kosten
- HomeWizard P1-meter, sockets en watermeter
- uurprijzen bij een dynamisch contract en stekkers die vanzelf schakelen op zonnestroom of goedkope uren
- meldingen op je telefoon (rookalarm, ketelstoring, lage CV-druk, kou, waterlek)
- buitenshuis veilig te bereiken via Tailscale, zonder poorten open te zetten

## Installeren

1. Installeer **Toon op Afstand** in de ToonStore. Het scherm herstart één keer.
2. Zet de tegel **Op afstand** op je scherm. Binnen ongeveer een minuut staat er een QR-code.
3. Scan de code met je telefoon en zet de pagina op je beginscherm.

## Wat het pakket op de Toon doet

- `toonopafstand.sh` kopieert `app/` naar `/mnt/data/toon-pwa/app` en maakt de link `/qmf/www/pwa`.
- Er komt één regel in `/etc/inittab` (`tpwa`) die de app bij het opstarten start. Met Buitenshuis aan komt er een tweede bij (`tpts`).
- Een kleine webdienst op poort 8099 voert opdrachten uit. Elke opdracht vraagt een geheim token; de firewall laat alleen het thuisnetwerk toe.
- Elke minuut draait een controle voor meldingen en slim schakelen.
- De thermostaatsoftware wordt niet gewijzigd. De Toon herstart niet, alleen het scherm.

`app/bin/tpwa-httpd-arm` is gebouwd uit `broncode/tpwa-httpd` (Go 1.23: `CGO_ENABLED=0 GOOS=linux GOARCH=arm GOARM=5 go build -trimpath -ldflags "-s -w"`) en wordt met sha256 gecontroleerd. Tailscale zit niet in het pakket: dat wordt pas na jouw keuze van pkgs.tailscale.com gehaald.

## Verbindingen naar buiten

Alleen als je de functie gebruikt: buienradar.nl (weer, vanaf je telefoon), ntfy (meldingen), Tailscale (buitenshuis), EnergyZero en easyEnergy (stroomprijzen), GitHub (ToonStore-lijst).

## Verwijderen

In de app: Menu › Over deze app › App van de Toon verwijderen. Verwijderen in de ToonStore haalt alleen de tegel weg; de app op je telefoon blijft dan werken.

## Update

Via de ToonStore. Instellingen en meetgeschiedenis blijven staan.
