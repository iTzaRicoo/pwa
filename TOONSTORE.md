# Toon op Afstand in de ToonStore zetten

Het pakket staat klaar in `toon-pwa-toonstore_3.6.0.zip` (of maak het opnieuw met `npm run toonstore`):

- `toonopafstand/`: de volledige inhoud van de repository. De app zit erin, dus de Toon downloadt niets van een andere plek.
- `catalogus/`: het blok voor `ToonRepo.xml` en de drie schermafbeeldingen.

## Zo werkt de ToonStore

Het tsc-script installeert alleen uit `github.com/ToonSoftwareCollective/<map>` en pakt de **tag** met precies het versienummer uit de lijst (`3.6.0`, zonder v). Release-bestanden gebruikt het niet. Je hebt dus een beheerder van ToonSoftwareCollective nodig die de repository `toonopafstand` aanmaakt of overneemt.

## Stappen

1. **Eerst zelf testen.** Kopieer `toonopafstand/` naar `/tmp/tpa` op je Toon en voer uit:
   ```
   rm -rf /qmf/qml/apps/toonopafstand*
   cp -r /tmp/tpa /qmf/qml/apps/toonopafstand-3.6.0
   ln -s /qmf/qml/apps/toonopafstand-3.6.0 /qmf/qml/apps/toonopafstand
   killall -9 qt-gui
   ```
   Dat is wat de ToonStore ook doet. Het scherm start opnieuw, de tegel *Op afstand* installeert of herstelt de app. Je instellingen en `/mob/` blijven. Gebeurt er niets, dan draait het tsc-script niet; start het dan met de hand: `sh /qmf/qml/apps/toonopafstand/toonopafstand.sh`.
2. **Kies een licentie** en zet die als `LICENSE` in de map (MIT is gebruikelijk). Zonder licentie mag niemand de code officieel verspreiden.
3. **Eigen repository.** Zet de inhoud van `toonopafstand/` op GitHub en maak de tag:
   ```
   cd toonopafstand && git init -b main && git add -A && git commit -m "Toon op Afstand 3.6.0"
   git tag 3.6.0 && git remote add origin https://github.com/iTzaRicoo/toonopafstand.git && git push -u origin main --tags
   ```
4. **Vraag TSC** om de repository over te nemen (tekst hieronder), via het Toon-forum of een issue bij `toonstore_AppRepository`.
5. **Pull request** op `ToonSoftwareCollective/toonstore_AppRepository`: het blok uit `ToonRepo-entry.xml` in `ToonRepo.xml`, de drie png's in de hoofdmap. Pas doen als de repository en de tag bij TSC bestaan.

`toon2only` staat op `yes`, omdat er nog niemand met een Toon 1 heeft getest. Werkt het daar ook, dan is dat één woord in de lijst.

## Bericht aan TSC

> Hoi, ik heb een app gemaakt voor de ToonStore: Toon op Afstand. Daarmee bedien je de Toon met je telefoon, thuis en via Tailscale onderweg. De app draait helemaal op de Toon. Op het scherm staat alleen een tegel met een QR-code.
>
> Willen jullie de repository overnemen als ToonSoftwareCollective/toonopafstand? De tag 3.6.0 staat klaar en is gelijk aan version.txt. Daarna doe ik de pull request voor ToonRepo.xml met drie schermafbeeldingen.
>
> Goed om te weten bij het nakijken: de app zet een regel in /etc/inittab, start een kleine webdienst op poort 8099 (met token, alleen thuisnetwerk) en bevat een ARM-programma van 5 MB dat uit de meegeleverde Go-broncode is gebouwd. De thermostaatsoftware blijft ongewijzigd en de app is vanuit de app zelf volledig te verwijderen.

## Volgende versies

1. Versie ophogen in `public/version.txt` (met v), bovenaan `tools/toonstore/Changelog.txt` hetzelfde nummer zonder v.
2. `npm run toonstore`, de inhoud pushen, tag maken.
3. Versienummer in `ToonRepo.xml` aanpassen (pull request).
