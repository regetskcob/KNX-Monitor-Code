---
title: "Fahrplan & Änderungen"
description: "Was als Nächstes kommt und was die letzten Versionen von Busclear in App, Home-Assistant-Add-on und Busclear Box gebracht haben, neueste zuerst."
layout: "roadmap"
aliases: ["/roadmap/"]
slug: "changelog"
---
Was die letzten Versionen von Busclear gebracht haben, neueste zuerst. App, Home-Assistant-Add-on und Busclear Box haben eine gemeinsame Versionsnummer. Jede Version liegt auf [GitHub](https://github.com/regetskcob/KNX-Monitor/releases); in Home Assistant zeigt das Add-on dieselben Hinweise vor einem Update (auf Englisch).

## 1.15.0 – 04.12.2026

- Zuverlässiger: Ein kurzer Ausfall des MQTT-Brokers stoppt Add-on und Box nicht mehr. Füllen andere Daten die Platte, bleibt der Verlauf erhalten und eine Mitteilung sagt Bescheid, statt Tag für Tag zu löschen.
- Busclear Box: Neue Boxen senden ab Werk nichts auf den Bus (nur lesen), das WLAN heißt „Busclear-Box-…“, die Uhr gilt erst mit NTP als gestellt, Anmelde- und Koppelseite gibt es auch auf Englisch, und die App zeigt, wenn die Box nach einem SSD-Ausfall von der SD-Karte läuft.
- Diagramme im Home-Assistant-Dashboard sind immer frei, egal welche Stufe die App hat. MQTT „Aufnahme aus“ pausiert jetzt nur und meldet das.
- Rückgängig: Raum löschen, Monitor leeren, Wächter und Gruppenadressen entfernen lassen sich zurücknehmen.
- Am Mac: Tastenkürzel und eine Menüleiste; auf allen Geräten „Erneut versuchen“ bei Fehlern und verständliche Meldungen statt roher Netzwerkfehler.
- Wiederholte KNX-Data-Secure-Telegramme zählen nicht mehr als abgewiesen; bricht die Leitung beim Verbinden ab, sagt die App das klar.
- Jede bezahlte Funktion zeigt vorher, zu welcher Stufe sie gehört; Beschriftungen ohne Großbuchstaben.
- Konto: Löschen verlangt eine frische Anmeldung. Betriebslösung: Gründung lässt sich nach einem Abbruch abschließen, Änderungen anderer im Team werden sicher erkannt.

## 1.14.1 – 03.12.2026

- Angelernte Namen: Die App schreibt sie nur noch auf Add-on oder Box, wenn sie dort niemand inzwischen geändert hat, und führt sie sonst zusammen. Zwei Geräte, die gleichzeitig anlernen, verlieren so keine Namen mehr.
- Wächter auf neue Sender: Bekannte Sender gelten je Anlage, und Add-on oder Box prüfen die Regeln weiter, auch wenn gerade keine App verbunden ist.
- Schaltspiele zählen nach Datenpunkttyp (auch Kanäle ohne „schalten“ im Namen, keine Jalousien und Dimmer), lassen unlesbare Tage aus und werten lange Stille auf dem Bus als nicht beobachtet.
- Korrekturen im Szenen-Inspektor, bei „Wer hat geschaltet?“, beim Quittieren von Hinweisen, in der Verteilerdoku und bei den Team-Funktionen (Rollen, Freigaben, der sichere Modus stoppt wiederholtes Senden).

## 1.14.0 – 02.12.2026

- Projektvergleich (Pro): zwei beliebige Projektstände vergleichen und sehen, welche Gruppenadressen und Geräte dazugekommen, weggefallen oder geändert sind, mit Filter, Suche und einem PDF für den Kunden auf deinem Briefkopf.
- Schaltspiele (Plus): wie oft jeder Relaiskanal schaltet, aus bis zu 30 Tagen Verlauf, mit Hochrechnung aufs Jahr, wie lange eine angenommene Lebensdauer von 100.000 Schaltspielen bei diesem Tempo reicht und Warnungen bei flatternden und stark beanspruchten Kanälen.
- Wächter auf neue Sender (Plus): meldet jede physikalische Adresse auf dem Bus einmal, die nicht im Projekt steht, mit einer Liste bekannter Sender, „als bekannt markieren“ und „aktuelle Sender übernehmen“. App, Add-on und Box prüfen ihn.
- Hinweise als beabsichtigt quittieren: Jeder Hinweis in der Analyse, der Projektprüfung oder einem Diagnosepaket lässt sich mit Begründung als in Ordnung markieren. Er zählt dann nicht mehr mit, bleibt aber sichtbar und steht in den Berichten.
- Werkzeuge zur Ursachenkette (Plus): ein Szenen-Inspektor (wer auf welche Szenennummer mit welchem Wert und welcher Verzögerung reagiert und was sich nach einem Einlernen geändert hat), „Wer hat geschaltet?“ für eine Adresse über die Aufnahme, 24 Stunden oder 7 Tage und Reaktionszeiten über den Langzeitverlauf.
- Angelernte Namen gelten überall: Wächter, Ereignisse, MQTT- und InfluxDB-Export, Berichte und die MCP-Werkzeuge in Add-on und Box zeigen sie. Mehrere Geräte, die an derselben Anlage anlernen, führen ihre Namen zusammen, statt sich zu überschreiben.
- Datenexport und Telegrammstrom an MQTT ([#11](https://github.com/regetskcob/KNX-Monitor/issues/11)) sind keine Vorschau mehr. Dazu gibt es eine Grafana-Vorlage mit InfluxQL für InfluxDB 1.
- Gerätezeichnungen werden über Hersteller und Bestellnummer aus dem Projekt zugeordnet, so bekommen mehr Geräte ihre eigene Zeichnung.
- Bauherren-Paket: `.knxplan`-Pakete öffnen die App aus Mail, Messenger oder Dateien, mit Hilfe in der App.
- Android: WLAN ist keine Voraussetzung mehr, die App lässt sich auch auf Geräten nur mit Ethernet installieren.

## 1.13.1 – 22.11.2026 (App-Beta)

- KNX RF zum Testen ([#13](https://github.com/regetskcob/KNX-Monitor/issues/13)): Hängt die App an einer Schnittstelle direkt am Funk (IP-RF-Koppler, RF-USB-Stick), zeigt das Geräteblatt für Funkgeräte Funksignal, Batterie sowie verlorene und wiederholte Telegramme. Gesundheitsprüfung und Wochenüberblick melden eine schwache Batterie und eine schlechte Funkstrecke. Im Demo-Haus funkt der Rauchmelder im Flur. Über einen Medienkoppler auf TP kommen diese Angaben nicht an. Rückmeldungen mit echten Funkgeräten bitte ins Issue.
- Topologie: Der Hinweis zu Funklinien läuft auf dem iPhone nicht mehr über.

## 1.13.0 – 22.11.2026

- Bedienen aus der Gerätezeichnung: Ein Schalter „Bedienen“ über Aktor- und Tasterzeichnungen schaltet das Senden scharf, ein Tipp auf einen Kanal oder eine Taste sendet wie ein Taster. Geschaltet gilt erst, wenn die Rückmeldung folgt; Tore, Türen, Schlösser, Alarme und Zentralfunktionen fragen jedes Mal nach.
- Neue Prüfungen: Kanalprüfung für Elektriker (schaltet jeden Kanal, prüft die Rückmeldung, fragt, was reagiert hat), Heizungsprüfung je Raum in Klartext, Übergabeprüfung mit den neun Dingen, die der Elektriker übergibt, Sperren (was gesperrt ist, von wem und seit wann), Räume mit einem Schalter je Funktion und Vorher/Nachher, um zu sehen, was sich am Bus geändert hat.
- Anlernen: Jede Adresse, die ohne Namen gehört wurde, steht in einer Liste und lässt sich direkt benennen, auch bei veraltetem Projekt; Name, Raum und Gerät sind mit dem vorbelegt, was schon bekannt ist.
- Aufgeräumtes Menü: Prüfungen, Fehlersuche, Unterlagen und Einrichtung haben je eine eigene Seite. Diagnosepaket, Sicherung und Übergabepaket führen Schritt für Schritt.
- Abnahmeprotokoll: hält fest, gegen welchen Projektstand die Anlage geprüft wurde, und die Kanalprüfung je Gerät.
- Filter mit regulären Ausdrücken (`re:`); die Objektliste zeigt das letzte Telegramm je Objekt.
- Aufnahmen sind sicherer: Eine laufende Aufnahme wird im Hintergrund und beim Verlassen des Monitors gesichert und endet bei 500.000 Telegrammen mit einer Sicherung.
- Sicherheit und Stabilität: Admin-Geräte auf `/pair` verwalten braucht das Box-Passwort, Schlüssel gehen nie per unverschlüsseltem HTTP an eine Box, nach dem Koppeln wechselt die App zu HTTPS mit dem festgelegten Zertifikat der Box, Verluste beim Routing zeigt die App als Hinweis, Verbinden lässt sich abbrechen.
- Box und Docker: Eine Prüfung startet einen hängenden Server neu; ein Server, der vor dem Start noch seinen Verlauf aufräumt, bleibt in Ruhe.
- Behoben: Die Demo konnte gespeicherte Ergebnisse der echten Anlage in Kanal-, Übergabe- und Sperrenprüfung ersetzen; Fußbodenheizung galt als Bodenfühler; Tore wie „Hallentor“ fragten vor dem Schalten nicht nach; ein leerer Busmonitor-Rahmen führte zu einem Fehler.

## 1.12.0 – 12.11.2026

- DALI über KNX ([#6](https://github.com/regetskcob/KNX-Monitor/issues/6)): Busclear zeigt, was ein KNX-DALI-Gateway auf dem Bus meldet: Fehler je Leuchte, den Zustand der Notlicht-Konverter und ihre Testergebnisse, mit Profilen für Gateways von ABB und MDT. Fehler lösen Alarme aus, das Prüfbuch der Notbeleuchtung gibt es als PDF. Busclear hört nur zu und adressiert oder programmiert keine DALI-Geräte.
- Gesundheitsprüfung für Home Assistant ([#12](https://github.com/regetskcob/KNX-Monitor/issues/12)): Mit der neuen Add-on-Option „Gesundheitsprüfung für Home Assistant“ (Docker und Box: `HEALTH_CHECK=true`) prüft der Server einmal am Tag und auf Wunsch die Regeln, die nur Aufzeichnung und Projekt brauchen. Er sendet dabei nie auf den Bus. Die Integration 1.3.0 bringt dafür den Dienst `knx_monitor.run_health_check` und die Sensoren „Gesundheit“ und „Befunde der Gesundheitsprüfung“. Standard aus.
- Ereignisse ohne Supervisor: Die Integration bekommt Wächter-Ereignisse und Auslöser jetzt auch von einer Busclear Box oder einem Docker-Container, über einen eigenen Kanal.
- Jedes Telegramm an MQTT ([#11](https://github.com/regetskcob/KNX-Monitor/issues/11)): Der Telegrammstrom lässt sich in der App einstellen (Exporte › Dauerhaft › Datenexport), ohne das Add-on neu zu starten: Filter, Rohdaten, letzter Wert je Adresse. Das MQTT-Gerät in Home Assistant hat einen Schalter zum Anhalten und Sensoren für gesendete und verworfene Telegramme.
- Koppeln ist sicherer: Die Kopplungsseite zeigt einen Einmal-Code statt des Schlüssels (zehn Minuten gültig), über unverschlüsseltes HTTP koppelt die App nicht mehr mit Adressen im Internet, und die Sperre nach Fehlversuchen übersteht einen Neustart. Apps bis 1.11.2 können den Code-Link nicht nutzen; für sie auf der Kopplungsseite „Schlüssel direkt anzeigen“ ankreuzen. Ein Name wie `nas.fritz.box` über HTTP wird abgelehnt: IP-Adresse, `.local`-Name oder HTTPS verwenden.
- Busclear Box und Docker: eine Sicherung des ganzen Servers (alle Anlagen mit Verlauf, Projekte, Einstellungen) als ZIP-Datei, und das Wiederherstellen; in den Box-Einstellungen der App oder im Browser auf der Kopplungsseite. Schlüssel und Passwörter stehen darin verschlüsselt mit einem Sicherungspasswort; Verlauf und Projekte sind lesbar, die Datei also sicher aufbewahren.
- Messpunkte ([#8](https://github.com/regetskcob/KNX-Monitor/issues/8)): Karten mit der Buslast je Messpunkt, die Spalte „Gesehen an“ in der breiten Telegrammtabelle, Suche mit Mehrfachauswahl, und Aufnahmen merken sich die Namen der Messpunkte und ihre Lücken.
- Bus auf dem Grundriss: Telegramme lassen Punkte auf deinem Grundriss aufleuchten, stille Geräte fallen auf; in der App, im Add-on und als Dashboard-Karte.
- Für Elektriker ([#5](https://github.com/regetskcob/KNX-Monitor/issues/5)): Abnahmeprotokoll mit Norm, Projektnummer, Gewährleistungsbeginn und Mangelfotos; ein Wartungsbericht, dessen Prüfpunkt „Gesundheitsprüfung“ die Prüfung startet und ihr Ergebnis übernimmt; eine Rückmeldung an den Kunden zu seiner Störungsmeldung; Folgepakete, die eine Anlage aktualisieren, statt sie doppelt anzulegen; Kundenakten für ein zweites Gerät als Datei mit Passwort; Projektstände mit dem Zeitraum, in dem sie galten; Import älterer Aufnahmen und ETS-Telegrammdateien.
- Breite Fenster: Über zwanzig Seiten (Datenexport, Kundenakte, Firma, Übergabepaket, Wächter, Home Assistant, Anlage anlernen, Anlagenbericht, Sicherung und weitere) nutzen auf Tablet, Mac und Desktop die Breite mit Spalten und Karten statt einer schmalen Liste. Am Telefon bleibt alles, wie es war.
- Mac: Das Fenster hat keinen eigenen Titelbalken mehr.
- „Telegramme heute“ beginnt nach einem Neustart mit der Aufzeichnung des Tages statt bei null.
- Absender in Busmonitor, Diagnose und Inbetriebnahme öffnen das Geräteblatt; Linien lassen sich antippen und zeigen die Linie im Monitor. Ein einzelnes Byte ohne bekannten Typ steht nur noch als Rohwert da.
- Behoben: Auf großen Telefonen quetschte der Hinweis „Keine Gruppenadressen“ über der Übersicht seinen Text auf einen Buchstaben je Zeile und schob die Übersicht aus dem Bild. Ein langer Wert in der Live-Spalte neben der Übersicht lief aus seiner Zeile. Die Kundenakte öffnete nicht, wenn eine Anlage doppelt in der Liste stand.
- Demo-Haus: Jeder Befehl bekommt seine Rückmeldung.

## 1.11.2 – 10.11.2026

- „Sendet nicht mehr“ erst nach langer Stille: Der Reparaturhinweis der Home-Assistant-Integration kommt jetzt frühestens nach zwölf Stunden ohne Telegramm, egal wie kurz der übliche Abstand der Adresse ist. Ein Präsenzmelder, der eine Stunde oder eine Nacht lang still ist, wird nicht mehr gemeldet. Die Stunden sind einstellbar: Option „Sendet nicht mehr nach (Stunden)“ im Add-on, `SILENT_AFTER_HOURS` für Docker und Box.
- Zeit, die die Aufzeichnung nicht abdeckt, zählt nicht mehr als Stille. Nach einer Pause der Aufzeichnung, einem Verbindungsabbruch oder einem Neustart galten zyklische Adressen als still, obwohl gar nichts aufgezeichnet wurde.
- Neu: der [Schnellstart als PDF](/schnellstart/busclear-schnellstart.pdf), drei Seiten, auch für alle, die KNX und ihre Anlage erst kennenlernen.

## 1.11.1 – 10.11.2026

- Behoben: Auf dem Telefon ließ sich die Übersicht nicht mehr scrollen, sobald die Karte „Letzte 7 Tage“ da war. Sie stand über der Liste und nahm den ganzen Bildschirm ein. Jetzt scrollt sie mit.
- Die Karte „Letzte 7 Tage“ lässt sich auf ihre Kernaussage einklappen, für die laufende Woche ausblenden oder abschalten. Zurück kommt sie über den Schalter „Wochenüberblick in der Übersicht“ im Menü „Mehr“. Die Wahl gilt je Gerät.
- Verbinden: Die Verbindungsart steht vor Gateway und Port. Bei „Home Assistant“, Routing und KNX-HAT entfallen die beiden Felder, weil sie dort nicht gebraucht werden.
- KNX RF: Funklinien aus dem Projekt (ETS, XKNX Editor, Home Assistant) sind in der Topologie als Funk gekennzeichnet, und Funkgeräte zählen im Wochenüberblick nicht mehr als „Ohne Telegramm“: Ein batteriebetriebener Sender meldet sich nur bei Bedarf. Signalstärke und Batteriezustand je Funkgerät stehen zur Abstimmung: [#13](https://github.com/regetskcob/KNX-Monitor/issues/13). Für die Kennzeichnung das Projekt einmal neu importieren.

## 1.11.0 – 10.11.2026

- Weniger Fehlalarme „sendet nicht mehr“: Gruppenadressen, die in Schüben senden (Dimmen, Jalousie während der Fahrt, Schalten mit Rückmeldung), gelten nicht mehr als zyklisch. Das betrifft den Reparaturhinweis der Home-Assistant-Integration und die Gesundheitsprüfung der App.
- Neue Karte „Letzte 7 Tage“ in der Übersicht (Add-on und Busclear Box): Telegramme je Tag, Buslast, Wiederholungen, wie lange aufgezeichnet wurde, und was einen Blick lohnt, etwa mehrere Zeitgeber, Lesestürme, sehr gesprächige Adressen, stille Geräte, unbekannte Absender und Verbindungsabbrüche.
- Projekt gegen Bus: Mit Add-on oder Box wertet die Projektprüfung auch die Aufzeichnung aus. Sie nennt Geräte, die senden, wo sie laut Projekt nicht senden, Befehle ohne Rückmeldung des Status, unbeantwortete Leseanfragen, Kontakte und Alarme, die tagelang auf 1 stehen, und Präsenzmelder, die fast jede Nacht auslösen. Für Adressen ohne Datentyp schlägt sie einen vor. Neu auch ohne Aufzeichnung: Geräte, die nie oder seit der letzten Änderung nicht mehr programmiert wurden.
- XKNX Editor: Busclear öffnet Projekte des [XKNX Editors](https://github.com/XKNX/xknx-editor) (`.xknx`), auch mit Passwort. Im Add-on übernimmt „Aus Home Assistant“ das Projekt der KNX-Integration. Befunde gehen als Korrekturen und Kommentare an den Editor, ein Gerät lässt sich nur lesend mit dem Projekt vergleichen. Programmiert wird nichts.
- KI-Zugriff (MCP): KI-Werkzeuge wie Claude können Aufzeichnung, Geräteaktivität, Befunde und Projektprüfung lesen. Nur lesend, standardmäßig aus, mit eigenem Token; einschalten unter Exporte › Dauerhaft › KI-Zugriff (MCP).
- Messpunkte ([#8](https://github.com/regetskcob/KNX-Monitor/issues/8)): Ein verbundener Messpunkt, der nichts hört, wird gemeldet. Das Zeitfenster zum Zusammenführen misst sich selbst. War ein Messpunkt weg, zeigen die Aufnahmen eine Lücke statt eines Busfehlers. Die Telegrammliste filtert nach Messpunkt oder nach „nur an einem Messpunkt gesehen“, und mit Messpunkten in mehreren Linien prüft die Topologie die Filtertabellen der Koppler gegen das Projekt. Als Ursprung gilt der Messpunkt auf der Linie des Senders (höchster Hop), nicht der schnellste: Ein kBerry meldet etwa 40 ms nach einer KNX-IP-Schnittstelle. Und die Auswertungen im Hintergrund halten den Bus nicht mehr kurz auf, Telegramme stehen dadurch nicht mehr doppelt in der Liste.
- Buslast in Prozent als Kennzahl und Diagrammvorlage, auch auf der Dashboard-Karte. Verbindungsabbrüche stehen sofort mit Grund im Verfügbarkeitsprotokoll, auch wenn die Verbindung binnen einer Minute zurückkommt.
- MQTT ([#11](https://github.com/regetskcob/KNX-Monitor/issues/11)): Mit der Option „Letzten Wert je Adresse behalten“ (Docker und Box: `MQTT_RETAIN_VALUES=true`) geht jeder neue Wert zusätzlich mit retain an `knx_monitor/value/1/2/3`. Wer sich später anmeldet, hat sofort den aktuellen Stand. Die Anleitung hat ein Node-RED-Beispiel.
- Home-Assistant-Integration 1.2.0 ([#12](https://github.com/regetskcob/KNX-Monitor/issues/12)): Nimmt eine Busclear Box oder ein Container den Schlüssel nicht mehr an, fragt Home Assistant nach einem neuen Kopplungslink, statt nur Fehler zu melden.
- Docker: Mit `PUID`/`PGID` läuft der Server ohne Root-Rechte, die Vorlage setzt 1000:1000.
- Lektionen: „Ausprobieren“ führt direkt zur Stelle in der App, von der die Lektion spricht. Am Mac fragt Teilen zuerst „Sichern unter …“ oder „Teilen …“.
- Mehrere Busclear Boxen an einer App: Jede Anlage und jede Box hat jetzt eine eigene Kennung. Zwei Boxen, deren Anlage gleich heißt, bleiben in der App zwei getrennte Anlagen, und eine Anlage bleibt dieselbe, wenn sie per Übergabepaket weitergegeben wird. Die Kennung gibt keinen Zugriff.
- Das KNX-Protokoll kommt jetzt aus den offenen Paketen [knx](https://pub.dev/packages/knx) und [knx_io](https://pub.dev/packages/knx_io).

## 1.10.0 – 8.11.2026

- KNX Monitor heißt jetzt **Busclear**, die KNX-Box heißt **Busclear Box**. Gleiches Add-on, gleiche Funktionen: Projekte, Aufzeichnungen, Einstellungen und Automationen bleiben. Bestehende Entitäten behalten ihre IDs (`knx_monitor_…`), Add-on-Slug und MQTT-Themen bleiben, die Box behält ihr WLAN `KNX-Box-…`. Die Website ist jetzt busclear.de (knx-monitor.de leitet weiter), Support per support@busclear.de.
- Messpunkte ([#8](https://github.com/regetskcob/KNX-Monitor/issues/8)): bis zu acht Verbindungen je Anlage, etwa eine Schnittstelle je Linie, zusammengeführt in einem Verlauf. Jedes Telegramm merkt sich, wo es zuerst gesehen wurde, und die weiteren Sichtungen mit Versatz und Hops. Die App zeigt die Linien als Chips, meldet einen ausgefallenen Messpunkt und zeigt den Weg durch die Anlage in den Telegrammdetails.
- Jedes Telegramm an MQTT, nachvollziehbar und mit Rohdaten ([#11](https://github.com/regetskcob/KNX-Monitor/issues/11)): laufende Nummer, Serverstart, Anlagen-ID, Zeit in Mikrosekunden, Hops, Gerätename des Senders und Projektstand. Neu: Rohdaten mitsenden, nur Rohdaten und ein Filter auf Gruppenadressen.
- Docker-Anleitung: Die Variablen des Telegrammstroms stehen in der Tabelle; jedes Release startet die veröffentlichte `compose.yaml` und das `docker run`-Beispiel zur Probe.

## 1.9.10 – 7.11.2026

- Vorschau für Tester: jedes Telegramm an MQTT ([#11](https://github.com/regetskcob/KNX-Monitor/issues/11)). Mit der neuen Add-on-Option „Jedes Telegramm an MQTT“ (Docker und Box: `MQTT_TELEGRAMS=true`) geht jedes Gruppentelegramm als JSON an `knx_monitor/telegram/1/2/3`, mit Zeit, Name, DPT, Wert und Einheit aus dem ETS-Projekt. Standard aus. KNX-Secure-Telegramme nur mit eigener Option, höchstens 500 pro Sekunde. Rückmeldung bitte im Issue.
- Home-Assistant-Integration 1.1.0 ([#2](https://github.com/regetskcob/KNX-Monitor/issues/2)): Ereignis-Entitäten, ein Gerätetrigger je Wächter, Bedingungen (Bus verbunden, Aufzeichnung an, Alarm offen, wenig Speicher) und ein Reparaturhinweis, wenn eine sonst regelmäßige Gruppenadresse verstummt. Ohne Supervisor (Home Assistant Container) verbindet sie sich mit KNX-Box oder Docker über einen Kopplungslink mit „Verwalten“.
- KNX-Box übersteht Stromausfälle sauberer ([#4](https://github.com/regetskcob/KNX-Monitor/issues/4)): Ohne Echtzeituhr startet die Uhr beim zuletzt gespeicherten Stand statt beim Datum des ersten Starts, bis dahin wird nichts nach Alter gepackt oder gelöscht. Das Systemprotokoll bleibt, die Neustartliste nennt den Grund.
- Nach einem Absturz zeigt die App einen Hinweis und führt zum Diagnosepaket; „Als Issue melden“ öffnet ein vorausgefülltes Formular nur mit Version, Plattform, Zeit und Art des Absturzes.
- KNX-Box: In den Box-Einstellungen zeigt „Raspberry Pi“ Temperatur, Höchstwert seit dem Start und Warnungen bei Unterspannung oder Drosselung.
- KNX-HAT (kBerry): Der Busmonitor zählt jetzt Rahmen, die das Modul gesehen, aber nicht weitergegeben hat, und die App erklärt es: Der kBerry gibt im Busmonitor etwa jeden zweiten Datenrahmen nicht aus, vollständig zeichnet die Box im Link Layer auf. Wiederanlauf nach Modul-Neustart und 115200 Baud an einer echten Linie getestet.
- Sicherheitsprüfung für Docker: Das UDP-Relais leitet nur KNXnet/IP an Gateway-Adressen weiter, ohne `LAN_ACCESS` hört der Container nur auf localhost (ein Reverse Proxy auf demselben Rechner braucht `LAN_ACCESS=yes`), Verwaltungsrechte gibt es nur mit dem Passwort, „Alle aussperren“ beendet auch Browser-Sitzungen, das erste Passwort braucht 8 Zeichen (`BOX_PASSWORD_FILE` für Docker Secrets), und gekoppelte Geräte können den Verlauf nicht mehr löschen oder den Server blockieren. Die Docker-Vorlage startet jetzt nur lesend (`READ_ONLY=0` zum Senden) und nutzt HTTPS auf Port 8443. Einzelheiten in der Docker-Anleitung.
- KNX-Box und Docker: eigene Anmeldeseite im Browser nur mit Passwort, statt des Browserfensters, das auch nach einem bedeutungslosen Benutzernamen fragte. „Abmelden“ auf der Kopplungsseite beendet die Sitzung, und ist sie abgelaufen, führt die Web-App selbst zurück zur Anmeldung. Apps und Werkzeuge wie curl melden sich weiter wie bisher an.
- Hinweise im Detailblatt eines Telegramms, Befunde, Sicherheitshinweise, Adresse, Name und Produkt im Geräteblatt sowie die Angaben für einen Fehlerbericht lassen sich markieren und kopieren, etwa für eine Frage im Forum.

## 1.9.9 – 6.11.2026

- Docker: `LAN_ACCESS` gilt jetzt bei jedem Start. Ein nachträglich gesetztes `LAN_ACCESS=yes` blieb bisher wirkungslos. Meldungen, Anmeldedialog und Einstellungsseite sprechen vom Zugriff aus dem Netzwerk und vom Passwort statt vom WLAN der Box, das es in Docker nicht gibt.
- Alarme in Add-on und KNX-Box nutzen die Namen, die du in der App korrigiert oder angelernt hast.
- Die Home-Assistant-Mitteilung zu Befunden sagt in Klartext, was los ist, und führt zur Seite des Add-ons.
- Diagnose- und Übergabepakete behalten korrigierte Namen von Gruppenadressen, damit die Aufgaben für die ETS erhalten bleiben.
- Topologie: Geräte mit einer Adresse außerhalb des Projekts, etwa das KNX-Modul einer Box auf der Werksadresse 15.15.255, stehen bei der Linie des Gateways mit Hinweis, statt als eigene Linie mit fehlendem Koppler.

## 1.9.8 – 5.11.2026

- Sicherheit und Tempo: Dieser Version gingen eine gründliche Prüfung aller Teile, ein Angriffstest und ein Lasttest mit 30 Tagen zu je 100.000 Telegrammen voraus.
- Diagramme über 7 und 30 Tage und die Statistik antworten deutlich schneller, auch wenn mehrere gleichzeitig zuschauen. Die Web-App lädt kleiner und beim zweiten Mal aus dem Zwischenspeicher.
- Den Verlauf auf „Aus“ zu stellen löscht ihn: Die App fragt jetzt vorher nach.
- KNX-Box und Docker: Das Box-Passwort lässt sich nur noch mit dem aktuellen Passwort ändern. Beim Koppeln gibt es die Stufe „Nur ansehen“, die nichts auf den Bus schickt. Gekoppelte Geräte sehen nur die aktive Anlage.
- Kopplungslinks von außen zeigen die Adresse und warnen bei unverschlüsselter Verbindung. Eine schon gekoppelte Box wird nur nach Rückfrage ersetzt.
- Namen von Gruppenadressen lassen sich in der App korrigieren und als Importdatei an die ETS zurückgeben.
- CSV-Exporte öffnen sauber in Excel, mit Umlauten, negativen Zahlen und Zeiten mit Zeitzone. Fehlermeldungen sind verständlicher, Löschen fragt nach oder lässt sich rückgängig machen.
- Home-Assistant-Integration 1.0.2: Ihre Dienste stehen nur Administratoren zur Verfügung.

## 1.9.7 – 4.11.2026

- Neu für Home Assistant: die Integration „KNX Monitor“ über HACS ([KNX-Monitor-HA](https://github.com/regetskcob/KNX-Monitor-HA)). Läuft das Add-on, meldet Home Assistant „Neues Gerät gefunden“. Danach gibt es Sensoren und den Schalter für die Aufzeichnung wie beim MQTT-Gerät, Geräte-Auslöser für Wächter, Alarme und die Busverbindung, die Dienste „Bericht erstellen“ und „Verlauf exportieren“, eine Diagnose zum Herunterladen und Reparaturhinweise, wenn der Bus länger weg ist oder der Speicher voll. Ein MQTT-Broker ist dafür nicht nötig.

## 1.9.6 – 4.11.2026

- Diagramme: Neben „Geladen“ gibt es jetzt „Heute“, „7 Tage“ und „30 Tage“ aus der dauerhaften Aufzeichnung von Add-on und KNX-Box. Ein Klick setzt das Fadenkreuz und bietet genau dort „Hier kommentieren“ an; der Kommentar hält den vorherigen und den aktuellen Wert jeder Linie fest.
- Übersicht: Alle Karten mit Werteverlauf zeigen ihn wieder, Schaltzustände wie Fenster und Licht als Blöcke für „Ein“. Die Verläufe zeichnen seltener neu.
- Beim Überfahren der Aktivitätsleiste siehst du, zu welcher Zeit der Balken gehört. Die Ursachenkette nennt die Ankunftszeit des Telegramms.
- Kommentare erscheinen auf iPad, Mac und im Browser als richtiger Dialog statt als schmaler Hinweis.
- Home-Assistant-Add-on: Läuft die Verbindung über die KNX-Integration, füllt das Add-on Lücken aus deren Telegrammspeicher (ab Home Assistant 2026.7). Nach der Installation siehst du also gleich, was Home Assistant schon aufgezeichnet hat, und ein Update reißt kein Loch mehr.
- Der ganze Verlauf lässt sich als ZIP mit einer ETS-Datei pro Tag exportieren, SpectrumKNX liest ihn in einem Rutsch ein. Auch auf der KNX-Box.

## 1.9.5 – 3.11.2026

- Der Verlauf von Add-on und KNX-Box lässt sich als Gruppenmonitor-Datei der ETS herunterladen. Dasselbe Format nutzen der Telegrammspeicher von Home Assistant und SpectrumKNX.
- Aufnahmen importieren liest jetzt auch Dateien aus Home Assistant, SpectrumKNX, der ETS 6, von Gira-Loggern und Node-RED knx-ultimate.
- Home Assistant: Das MQTT-Gerät „KNX Monitor“ liefert Buslast, offene Alarme, Verfügbarkeit der letzten 24 Stunden und den freien Speicher, dazu zwei neue Blueprints.

## 1.9.4 – 3.11.2026

- KNX Monitor ist Open Source unter der GPLv3: [KNX-Monitor-Code](https://github.com/regetskcob/KNX-Monitor-Code). Alles, was der Server auf den Bus schickt, läuft durch eine einzige Datei.
- Neue Option „Nur lesen“ im Add-on, von Anfang an eingeschaltet: Der Server sendet nichts auf den Bus, auch keine Leseanfragen. Aufzeichnung und Auswertung laufen weiter. Docker und KNX-Box haben dasselbe als Schalter.
- Im dunklen Modus haben Umrisse etwas mehr Kontrast.

## 1.9.3 – 2.11.2026

- Neue Oberfläche: ein grüner Statuskasten über Übersicht, Details und Live, Karten im Raster, ein Schreiben-Knopf oben und eine Live-Liste, die mit Adresse und Namen beginnt.
- Das Menü ist nach Aufgaben sortiert, mit Symbolen; Auswertungen stehen für sich.
- Die Kommunikationskarte zeigt Geräte in Ebenen und Zoomstufen, Topologie und Projekt-Abgleich öffnen schneller.
- Konten gibt es vorerst nicht mehr: Die App meldet nichts mehr an und spricht mit keinem Kontodienst. Deine Daten auf dem Gerät bleiben, wie sie sind.

## 1.9.2 – 1.11.2026

- Neu für alle, die planen oder bauen: der Hausplan, ganz ohne Gateway, im Home-Assistant-Add-on, im Browser der KNX-Box und in der Linux-App. Du gehst deinen Alltag durch, daraus entstehen Raumbuch und Grundriss fürs Gespräch mit dem Fachbetrieb. Leuchten und Steckdosen legst du als schaltbar, dimmbar oder mit Dauerstrom fest, die App rechnet den Kanalbedarf aus und gibt die Geräteliste als CSV und PDF aus. Dazu kommen alle Ebenen samt Außenbereich, Prüfungen wie der Taster im Türaufschlag, Fristen je Bauart, Angebots-Check, PDF mit Maßen und DXF. Der Katalog ist nach bestem Wissen zusammengestellt und ersetzt keine Elektroplanung.
- Vor dem Schreiben auf den Bus erscheint ein Hinweis, dass das ein Eingriff in die Anlage ist. Du kannst ihn ausblenden und auf der Startseite wieder einschalten; das Ausblenden steht mit Datum im Diagnosepaket.
- Sicherheit in den Apps: Kopplungslinks warnen bei fremden Adressen, Sicherungen enthalten keine Kauf-Schlüssel mehr, die Verschlüsselung ist rund zehnmal schneller.
- KNX-Box und Add-on: HTTPS, Pflichtwechsel des Passworts vom Aufkleber, getrennte Rollen und mehr Schutz gegen kaputte Telegramme und volle Datenträger.
- Bedienung: Am Telefon macht die Suche Platz, die Tastatur passt zum Feld und schließt beim Scrollen. Am Mac, unter Windows und am iPad mit Tastatur gibt es Kürzel und ein Menü per Rechtsklick auf Telegramme.

## 1.9.1 – 31.10.2026

- Deine Daten: Die Apps verschlüsseln ihre Dateien jetzt mit AES-256-GCM, der Schlüssel liegt im Schlüsselbund des Systems. Ohne nutzbaren Schlüsselbund (Linux ohne libsecret) bleiben sie unverschlüsselt, Einstellungen wie das Gateway ebenfalls.
- App-Sperre auf Wunsch: Face ID, Fingerabdruck, Windows Hello, Gerätecode oder App-Passwort samt Notfallschlüssel als PDF.
- Sicherung: alles von diesem Gerät in eine Datei mit eigenem Passwort, in den Apps, Format offen beschrieben.
- Diagnosepaket: Bildschirmfotos gehen nur noch mit, wenn du sie einschaltest.
- Fotos des Verteilers und Etiketten mit QR-Code je Anlage.
- Konto (freiwillig): Zwei-Faktor-Anmeldung, Export der Kontodaten, ein entferntes Gerät verliert seine Sitzung auf dem Server.
- KNX-Box und Add-on: Eine Aufzeichnung ohne bekannte Uhrzeit bleibt nach einem Neustart sichtbar und läuft nach der Aufbewahrung ab wie jeder andere Tag. Springt die Uhr beim Packen, wird kein Tag mehr überschrieben. Projekt und Keyring werden beim Wiederverbinden geprüft. Die Passwortprüfung hält Server und Aufzeichnung nicht mehr auf. Das Beenden hängt nicht mehr an einem KNX-HAT, der nicht antwortet.

## 1.9.0 – 29.10.2026

- Für Einsteiger: Die Anlage lässt sich jetzt ganz ohne ETS-Projekt anlernen – Taster drücken, benennen, fertig; daraus entsteht ein eigenes Projekt. Ohne Expertenmodus zeigt die Live-Liste jedes Telegramm als Satz („Taster Flur hat Küchenlicht eingeschaltet“).
- Neu: Verbindungshilfe, die Schritt für Schritt erklärt, warum das Gateway nicht antwortet; eine Ampel auf der Startseite mit Wochenbericht; „KNX lernen“ mit kurzen Lektionen.
- Ursachenkette und Reaktionszeiten: was ein Telegramm ausgelöst hat und wie schnell die Rückmeldung kam, ohne Expertenmodus in denselben Sätzen wie die Live-Liste.
- Home Assistant: Die erzeugte KNX-Konfiguration schlägt auf Wunsch auch Geräte vor. Dazu Sicherheits-Check, Geräteinventar (Hersteller, Seriennummer, Firmware) und ein Forenpaket mit allen Angaben für eine Frage im Forum.
- Projekt-Abgleich mit neuen Prüfregeln: mehrere Leseantworten, Adressen ohne Sender oder Empfänger, volle Linien, ungefilterte Hauptgruppen 14/15, Adressen ohne Namen oder Datentyp und Zentral-Aus/Ein. „Aufgaben für die ETS“ sammelt alles als Liste und PDF, die Gruppenadressen auch als ETS-Import (Vorschau).
- Für Elektriker: Durchklingeln mit Klangquittung (jeder Taster quittiert hörbar, vorher ein Testton: „Gehört? Dann kann’s losgehen.“), Abnahmeprotokoll mit Unterschrift auf dem Gerät und Fehlerjagd, die mit der KNX-Box sporadische Fehler über Tage fängt.
- Dashboard: Diagramm-Karten mit Vorlagen und Bus-Kennzahlen, Vorlagen lassen sich teilen.
- Aktoren ohne Herstellergrafik haben jetzt eine neutrale Frontansicht mit Kanälen, Beschriftungsfeldern und Busklemme.
- Ausfallsicherheit: Die App startet auch mit beschädigten Einstellungen oder Anlagendateien und stellt sie aus Sicherungen wieder her. Die KNX-Box behält beim Update die alte Version und springt zurück, wenn die neue nicht startet.
- Home-Assistant-Add-on und KNX-Box: Ein Verbindungsversuch mit einem anderen Gateway stellt Daueraufzeichnung und Fehlerjagd erst um, wenn die neue Verbindung steht. Die Verbindungshilfe erscheint jetzt auch dort.
- KNX-Box (Vorschau): Boden für die Hutschiene mit angeschraubtem Federclip; empfohlen ist Variante 1.

## 1.8.4 – 26.10.2026

- KNX-Box (Vorschau): Die Box kann sich jetzt über das Aufsteckmodul kBerry von Weinzierl direkt mit der KNX-Linie verbinden, ohne KNX/IP-Gateway. Als Verbindungsart „KNX-HAT (kBerry)“ wählen (Expertenmodus); ein Busmonitor-Modus mit Quittungen ist auch dabei.
- KNX-Box: Der Browser fragt nicht mehr bei jedem „Verbinden“ erneut nach dem Passwort, und der Monitor öffnet jetzt auch in Safari und auf iPad und iPhone. Beim Anmelden geht jeder Benutzername, es zählt nur das Passwort der Box.
- KNX-Box: Die Box startet jetzt auch ohne USB-SSD (die Daten bleiben dann auf der SD-Karte), und mit hinterlegtem SSH-Schlüssel darf das Wartungskonto sudo nutzen.
- KNX-Box: Die Verbindungstexte auf der Box sagen „Box“ statt „Add-on“.

## 1.8.3 – 25.10.2026

- Neue Einführung auf dem Verbinden-Bildschirm: drei Kapitel (Grundlagen, Auswerten, Expertenmodus) mit echten Ansichten im Demo-Haus. Im Add-on und auf der KNX-Box laufen alle drei am Stück, und die letzte Karte öffnet das Demo-Haus. Der Knopf hebt sich ab, solange ein Kapitel ungesehen ist.
- Geräteblatt: Die Aktionsknöpfe brechen auf schmalen Telefonen nicht mehr um; sie stehen nebeneinander, solange sie passen, sonst untereinander.
- KNX-Box (Vorschau): Das druckbare Gehäuse gibt es jetzt als eine schlanke Variante für Pi 3B bis 5 mit kBerry, mit Modulbrücke, USB-Abdeckung, optionalem Sockel für die Hutschiene und Probedrucken für die Gewindeeinsätze und den Deckel. Gedruckt wird mit 0,2 mm Schichthöhe.

## 1.8.2 – 25.10.2026

- KNX-Box (Vorschau): vorbereitet für den direkten Anschluss an die KNX-Linie mit dem Aufsteckmodul KNX BAOS 838 kBerry von Weinzierl für den Raspberry Pi. Das Image gibt die serielle Schnittstelle für das Modul frei, und die Box-Einstellungen in der App können es testen: Antwort, unterstützte Modi, Telegramme und ein Busmonitor mit Quittungen. Aufgezeichnet wird vorerst weiter über IP.
- Die Box-Seite hat eine Anleitung für Bastler und ein druckbares Gehäuse mit einer Variante für den kBerry (beides Vorschau, noch nicht an echter Hardware getestet).

## 1.8.1 – 25.10.2026

- KNX Monitor läuft auch als Docker-Container ohne Home Assistant (etwa neben ioBroker, auf einem NAS oder unter Proxmox): ein Image für amd64 und arm64, `ghcr.io/regetskcob/knx-monitor`, mit Passwort und optional MQTT.
- MQTT: Jeder Wert erscheint zusätzlich als eigenes Topic, und der Broker lässt sich außerhalb von Home Assistant über Umgebungsvariablen einstellen.

## 1.8.0 – 25.10.2026

- Automationen: Das Add-on löst die Ereignisse `knx_monitor_watcher`, `knx_monitor_alarm` und `knx_monitor_bus` aus, auch ohne offenen Browser. Drei Blueprints zum Import mit einem Klick sind in der Dokumentation verlinkt.
- Mit einem MQTT-Broker (Mosquitto) erscheint das Add-on als Gerät „KNX Monitor“: Bus verbunden, Schalter für die Aufzeichnung, Telegramme pro Minute und heute, Wiederholungen, letztes Telegramm, Ereignis-Entitäten und Gerätetrigger für jeden Wächter und für Alarme und Störungen.
- Neue Optionen `alarm_notifications` und `watcher_notifications`: schalten die Mitteilungen ab, wenn du über eigene Automationen benachrichtigst.
- Ist die KNX-Integration eingerichtet, schlägt das Add-on vor, ihre Verbindung mitzunutzen, statt einen eigenen Tunnel zu belegen.
- Das Menü zeigt die Version von App und Add-on; Diagnosepakete enthalten Add-on-Version, Bildschirmgröße und Zeitzone.

## 1.7.9 – 24.10.2026

- Nach einem Verbindungsabbruch, etwa wenn die Home-Assistant-App im Hintergrund war, holt die Ansicht die verpassten Telegramme aus der Aufzeichnung, statt direkt hinter den alten weiterzumachen.
- Aktivitätsleiste „Heute“: Der Rest des Tages ist eine schlichte Linie, statt wie eine Lücke in der Aufzeichnung auszusehen.
- Details: Der Verlauf zeigt die letzten 40 Werte; im Vollbild alle, zum Scrollen.

## 1.7.8 – 23.10.2026

- Behoben: Die Add-on-Seite blieb seit 1.7.1 leer. Sie startet wieder, ebenso die Webseite der KNX-Box.
- Statistik: Lastspitzen und Zellen der Heatmap filtern den Monitor nach Zeit (neuer Filterbegriff `zeit:`, z. B. `zeit:14:05-14:10`); auf Englisch heißt der Absenderfilter `from:`.
- Die Gesundheitsprüfung zeigt beim Einlesen ihren Fortschritt und neben „Jetzt prüfen“ die voraussichtliche Dauer.
- Übersicht ohne ETS-Projekt: Erratene Datums- und Zeitwerte stehen groß da, die Rohbytes klein darunter.
- Lange Werte im Verlauf brechen um, statt aus den Details zu laufen.

## 1.7.7 – 23.10.2026

- KNX-Box: Das Druckblatt hat zwei gleich große Aufkleber, Aufkleber 1 für die App oben auf die Box und Aufkleber 2 mit dem WLAN unten drauf.

## 1.7.6 – 23.10.2026

- KNX-Box: Nach dem ersten Start liegt auf der SD-Karte je Sprache ein Druckblatt mit dem Aufkleber zum Ausschneiden, WLAN-Code, Passwörtern, dem Link zur Linux-App und den nächsten Schritten.

## 1.7.5 – 23.10.2026

- Kommentare an Telegrammen, Diagrammen und Aufnahmen, mit bis zu drei Bildschirmfotos. Telegrammlisten markieren kommentierte Adressen; alle Kommentare stehen unter Werkzeuge › Kommentare.
- Zeitleiste für Aufnahmen: eine Spur je Gruppenadresse, ziehen und zoomen, ein Tipp auf ein Telegramm kommentiert es.
- „Fehler melden“: Aufnahme starten, den Fehler nachstellen, jedes Mal „Jetzt ist es passiert“ tippen und das Diagnosepaket an deinen Elektriker schicken.
- Ein geöffnetes Diagnosepaket zeigt Befunde: das Problem mit Bildschirmfotos, automatische Hinweise (Verbindung, Secure, Wiederholungen, unbeantwortete Lesungen, Ausfälle), Kommentare und die aktivsten Adressen.
- Eine Seite für alle Exporte: Telegramme als PDF, CSV oder ETS-Datei, Berichte (Busstatistik, Gesundheitsprüfung, Inbetriebnahmeprotokoll), ein gemeinsames ZIP und die letzten Exporte zum erneuten Teilen.
- PDFs entstehen im Hintergrund und teilen lange Tabellen auf Seiten auf; große Gesundheitsberichte frieren die App nicht mehr ein.
- KNX-Box: ab Werk nur im eigenen WLAN erreichbar; der Zugang über das Netzwerkkabel lässt sich in der App einschalten.

## 1.7.3 – 22.10.2026

- Das Add-on verlinkt seine Website knx-monitor.de mit Support, Datenschutzerklärung und FAQ.

## 1.7.2 – 22.10.2026

- Aktoren aller Hersteller nutzen wieder die eigene Zeichnung der App. Gerätegrafiken, die nur zum Testen gedacht waren, sind nicht mehr enthalten.

## 1.7.1 – 22.10.2026

- Topologie und die Details zu Geräten, Kopplern und Aktoren brauchen im Add-on viel weniger CPU: keine Animationen, Zeichnungen aktualisieren höchstens einmal pro Sekunde.
- Das Diagnosepaket enthält die ganze Sitzung statt der letzten 5.000 angezeigten Telegramme und kann Tage aus dem Langzeitverlauf als Quelle nutzen.
- Diagrammkacheln zeigen Werte über die Zeit wie das Diagramm im Vollbild, Ein/Aus-Werte als schmale Bänder.
- Dialoge, Favoriten und Pins wirken klarer; die Web-App startet in den Farben des Startbildschirms.

## 1.7.0 – 21.10.2026

- Wächter laufen im Add-on: Sie arbeiten auch ohne offenen Browser weiter und schicken eine Mitteilung in Home Assistant (auch als Push mit `notify_service`). Wächter liegen im Add-on, alle Browser teilen sie.
- Der Busmonitor funktioniert neben dem Add-on: Das Add-on gibt seinen Tunnel ab, solange der Busmonitor offen ist (vorher meldete das Gateway keine freien Tunnel).
- Wer das Panel von KNX Monitor verlässt und zurückkommt, behält die letzten Werte und Telegramme, statt leer anzufangen.
- Der Import des ETS-Projekts zeigt seinen Fortschritt und öffnet passwortgeschützte ETS5-Projekte schneller.
- Die Topologie bleibt auch bei langen Aufnahmen flüssig.
- Diagramme: Ein/Aus-Werte bekommen eine eigene Zeile; Diagramme lassen sich mit Projektadressen vorbereiten, die noch nichts gesendet haben; „Freie Auswahl“ entfällt.
- Die Projektprüfung nutzt auf breiten Bildschirmen zwei Spalten.
- Die Seitenleiste beginnt mit der Übersicht.

## 1.6.0 – 21.10.2026

- Topologie: Linien, Koppler und Geräte als Baum mit Detailbereich. Linienkoppler, Netzteile, Aktoren, Taster, Präsenzmelder, Wetterstationen und Rauchmelder sind gezeichnet wie die echten Geräte, mit Status-LEDs und Telegramm-Pulsen auf der Busleitung.
- Schaltobjekte lassen sich direkt aus der Objektliste und der Topologie mit 0/1 senden.
- Der Projekt-Import liest die Flags der Kommunikationsobjekte (K L S Ü A); der Projekt-Abgleich vergleicht das ETS-Projekt auch ganz ohne Busverkehr.
- Werte ohne Projekt: 3- und 8-Byte-Werte erscheinen als Datum und Uhrzeit.
- Diagnosepaket für den Support: Fehlerbericht, Aufnahme, Projekt und technische Angaben als ZIP, ohne persönliche Daten.
- Daten liegen jetzt je Anlage; vorhandene Daten ziehen beim Start in die erste Anlage um.

## 1.5.1 – 19.10.2026

- Sicherheit im Add-on: Die Busverbindung mit den IP-Secure-Passwörtern und die Zugangsdaten der KNX-Box sind über den Dateispeicher des Add-ons nicht mehr erreichbar.

## 1.5.0 – 19.10.2026

- Neues Aussehen mit Horizont, dem Design-System aller meiner Projekte. In Home Assistant übernimmt das Add-on die neutralen Farben von Home Assistant, Akzent, Schrift und Linien bleiben.
- Neues Symbol: eine Busklemme auf der grünen Busleitung.
- Werte, Adressen und Zeiten in einer Schrift mit fester Breite; jeder Status hat ein Zeichen und ein Wort, nicht nur eine Farbe.
- Aufnahmen: Langes Drücken auf Aufnehmen behält die letzten 10 Sekunden. Vor einer Wiedergabe lassen sich Werte ändern und Telegramme entfernen.
- Diagramme werden je Anlage gespeichert und erscheinen als eigene Sektion in der Übersicht.
- Ab 600 px ist das Menü eine Seitenleiste.

## 1.4.0 – 18.10.2026

- Schnellfilter wie „Unbeantwortet“ wirken jetzt auch in Übersicht und Objekten.
- Raumnummern wie „OG K1“ in ETS-Namen werden erkannt, Objekte landen im richtigen Raum.
- Sichereres Speichern: Ein abgebrochener Schreibvorgang hinterlässt keine leere Datei mehr.

## 1.3.0 – 17.10.2026

- Neu im Add-on: die dauerhafte Aufzeichnung. Das Add-on hält selbst eine Busverbindung offen, auch ohne offenen Browser, verbindet sich nach Aussetzern sofort neu und schreibt den Verlauf. Alle offenen Ansichten teilen sich diesen einen Tunnel.
- Verbindungsarten: Tunnel über UDP oder TCP, feste Tunneladresse, KNXnet/IP-Routing, KNX IP Secure und ein Home-Assistant-Modus, der die Telegramme der KNX-Integration ohne eigenen Tunnel mitliest.
- KNX Data Secure: Keyring aus der ETS importieren, gesicherte Telegramme werden live und in der Aufnahme entschlüsselt.
- Alarm-Mitteilungen kommen jetzt vom Add-on selbst, Langzeitstatistik mit Aktivitäts-Heatmap.

## 1.2.0 – 17.10.2026

- Neu: Werkzeug „Gesundheit“. Es liest bekannte Status-Adressen, meldet verstummte Adressen, überwacht Zyklen, prüft Plausibilität, Datentyp je Absender und Busqualität.
- Neu: Inbetriebnahme-Checkliste mit Notizen und PDF-Protokoll.
- Die Kommunikationskarte startet mit einer Übersicht aller Adressen und Geräte.
- Sender und Empfänger aus dem ETS-Projekt anhand der Flags; Tunneladressen getrennt in der Topologie.
- Das Add-on kommt als fertiges Image für amd64 und aarch64.

## 1.1.0 – 15.10.2026

- Alarm-Mitteilungen über Home Assistant, Busmonitor mit allen Frames samt Quittungen, Topologie mit Linien und Kopplern.

## 1.0.0 – 14.10.2026

Der erste Tag: An einem Tag entstand aus einer Idee die erste Fassung der App, und am Abend lief sie schon als Add-on in der Seitenleiste von Home Assistant.

- Verbindung per KNXnet/IP-Tunnel, Gruppenmonitor live, Werte schreiben.
- Gruppenadressen aus der ETS als CSV oder direkt aus der Projektdatei (.knxproj), PDF-Export ausgewählter Telegramme.
- Übersicht nach Räumen und Objekten, Verlaufsdiagramme, Aufnahmen mit Wiedergabe und Trigger-Aufnahme mit Vor- und Nachlauf.
- Diagnose: Status lesen, Programmiermodus finden, Adressen prüfen, Geräteinfo, Linienscan, Kommunikationskarte, Statistik und Projekt-Abgleich.
- Deutsch und Englisch, iPhone, iPad, Mac und Home-Assistant-Add-on.
