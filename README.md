# Tenbar

Native macOS-Taskleiste mit Startmenü im Stil von Windows 10. Neuaufbau als Swift Package.

![Tenbar in Aktion](docs/demo.gif)

## Stand (Kern)

- Eine Taskleiste pro Bildschirm. Jedes Fenster erscheint auf dem Bildschirm, auf dem es überwiegend liegt.
- Vollbild: Auf einem Bildschirm mit einer Vollbild-App (z. B. Remotedesktop) wird die Taskleiste ausgeblendet. Das gilt für macOS-Vollbild und für Fenster, die den ganzen Bildschirm bedecken.
- Fenster über der Taskleiste halten (standardmäßig an, abschaltbar per Rechtsklick auf Start → „Einstellungen …“): macOS kennt keine API, mit der eine App Bildschirmfläche reservieren kann. Reicht ein Fenster vom oberen Rand bis hinter die Taskleiste (z. B. nach dem Maximieren), verkleinert Tenbar es, sodass es über der Leiste endet. Fenster, die man selbst nach unten zieht, bleiben, wo sie sind. Das gilt auch für schwebende Fenster, die nicht in der Taskleiste stehen (z. B. das Anruffenster von Teams). Während die Maustaste gedrückt ist (Ziehen, Größe ändern), wartet Tenbar damit. Fenster fester Größe und Vollbild bleiben unverändert.
- Gruppierung wie bei Windows 10 (umschaltbar per Rechtsklick auf Start oder eine leere Stelle der Taskleiste → „Einstellungen …“):
  - **Immer gruppieren:** eine Symbol-Schaltfläche pro App, angeheftete Apps und ihre Fenster verschmelzen. Bei mehreren Fenstern zeigt ein Zähler die Anzahl, ein Klick öffnet die Fensterliste.
  - **Nie gruppieren:** eine beschriftete Schaltfläche pro Fenster, an der Position der angehefteten App.
- Reihenfolge: Angeheftete Apps, die nicht laufen, stehen ganz links. Danach folgen die offenen Apps, zuerst die angehefteten (in Pin-Reihenfolge), dann die übrigen.
- Beschriftungen (standardmäßig an, pro Bildschirm abschaltbar per Rechtsklick auf Start): Laufende Apps zeigen bei einem Fenster dessen Titel, bei mehreren den App-Namen. Angeheftete Apps ohne Fenster bleiben reine Symbole.
- Uhr rechts in der Taskleiste (Uhrzeit über Datum, Wochentag als Tooltip). Pro Monitor ein- und ausschaltbar per Rechtsklick auf die Taskleiste → „Uhr auf diesem Bildschirm anzeigen“; standardmäßig auf allen Monitoren an.
- Papierkorb links neben der Uhr: Dateien und Ordner darauf ziehen legt sie in den Papierkorb („Zurücklegen“ im Finder funktioniert). Klick öffnet den Papierkorb im Finder, Rechtsklick bietet „Papierkorb öffnen“ und „Papierkorb entleeren …“ (mit Rückfrage auf dem Monitor der jeweiligen Taskleiste). Pro Monitor ein- und ausschaltbar per Rechtsklick auf die Taskleiste → „Papierkorb auf diesem Bildschirm anzeigen“; standardmäßig auf allen Monitoren an. Das Symbol ist das macOS-Papierkorb-Symbol und zeigt voll/leer mit der Anzahl der Objekte als Zähler (alle 2 Sekunden geprüft über die Eintragsanzahl von `~/.Trash`, ohne Festplattenvollzugriff).
- YouTube-Miniplayer links neben dem Papierkorb: Ein Klick öffnet über der Taskleiste ein kleines Fenster mit dem offiziellen YouTube-Player. Link einfügen (⌘V, alle üblichen Formen wie `youtube.com/watch?v=…`, `youtu.be/…`, Shorts) und Enter drücken. Liegt beim Öffnen ein YouTube-Link in der Zwischenablage, wird er vorgeschlagen; Rechtsklick → „YouTube-Link aus Zwischenablage abspielen“ startet ihn direkt. „AirPlay“ unter dem Video öffnet die AirPlay-Auswahl und schickt nur dieses Video an das gewählte Gerät (z. B. HomePods); die Tonausgabe des Macs bleibt unverändert. Damit AirPlay greift, spielt der Player YouTubes einfachen Videostream statt Media Source Extensions (die WebKit nicht per AirPlay weitergibt); das Bild ist dadurch auf 360p begrenzt. Der Knopf sitzt im YouTube-Player selbst, weil WebKit die Auswahl nur nach einem Klick dort öffnet. Schließen blendet das Fenster nur aus, die Wiedergabe läuft weiter (Pause per Rechtsklick auf das Symbol); läuft sie über AirPlay, zeigt das Symbol das AirPlay-Zeichen. Der Stern oben im Player merkt sich das aktuelle Video samt Titel (gespeichert über Neustarts hinweg). Gemerkte Videos stehen als Liste unter dem Link-Feld: Klick spielt ab, das x beim Überfahren entfernt den Eintrag; per Rechtsklick auf das Symbol stehen sie auch unter „Gemerkte Videos“. Endet ein Video, läuft automatisch das nächste gemerkte Video, nach dem letzten wieder das erste (auch bei ausgeblendetem Player); ein nicht gemerktes Video führt zum ersten der Liste. Ohne gemerkte Videos stoppt die Wiedergabe. Der Vorspul-Knopf neben Play springt sofort zum nächsten. Videos, deren Kanal das Einbetten verbietet, lassen sich per „Auf YouTube öffnen“ im Browser abspielen. Pro Monitor ein- und ausschaltbar per Rechtsklick auf die Taskleiste → „YouTube-Miniplayer auf diesem Bildschirm anzeigen“; standardmäßig an.
- Klick auf ein einzelnes Fenster holt es nach vorn; ist es bereits aktiv, wird es minimiert.
- Kontextmenü: App öffnen, an die Taskleiste anheften oder lösen, an diesen Bildschirm binden, mit Tenbar starten, Fenster bzw. alle Fenster schließen, App beenden.
- „An diesen Bildschirm binden“ (Kontextmenü eines Taskleisten-Symbols, gespeichert pro Display-UUID): Offene Fenster der App wandern sofort auf diesen Monitor, neue Fenster erscheinen immer dort, egal von wo die App geöffnet wurde. Stellt die App kurz nach dem Öffnen ihre alte Position wieder her, holt Tenbar das Fenster 4 Sekunden lang zurück; danach lässt es sich frei verschieben. Ist der Monitor nicht angeschlossen, gilt die Bindung nicht.
- „Mit Tenbar starten“ (Kontextmenü in Taskleiste und Startmenü): Tenbar öffnet diese Apps nach dem eigenen Start nacheinander, sofern sie noch nicht laufen. Zuverlässiger als macOS-Anmeldeobjekte, z. B. für Teams. Rechtsklick auf die Taskleiste → „Einstellungen …“ → „Startprogramme verwalten …“ öffnet ein Fenster, in dem sich die Reihenfolge (Ziehen oder Pfeile) und pro App die Wartezeit (0–300 s, Standard 3 s) und pro App „Vordergrund“ (Standard, App öffnet mit Fenster) oder „Hintergrund“ einstellen sowie Apps hinzufügen und entfernen lassen. Die Wartezeit zählt ab dem Start der vorherigen App, bei der ersten ab dem Start von Tenbar; Apps, die beim Start von Tenbar schon laufen, werden ohne Wartezeit übersprungen. Startet sich eine App in der Zwischenzeit selbst (z. B. Teams über den eigenen Autostart, dann ohne Fenster), öffnet Tenbar sie trotzdem, wenn sie an der Reihe ist, damit ihr Fenster erscheint.
- Untermenü „Neu“ im Kontextmenü laufender Apps: Tenbar liest per Bedienungshilfen das Ablage-/File-Menü der App und bietet dessen „Neu…“-Befehle an, der ⌘N-Befehl zuerst (z. B. „Neues Fenster“ im Finder, „New Solution…“ in Rider). Ein Klick holt die App nach vorn und löst den Menüpunkt aus. Gelesen wird beim Überfahren des Symbols, höchstens alle 2 Sekunden.
- Drag & Drop: Angeheftete Apps lassen sich auf der Taskleiste umsortieren (wird gespeichert), laufende Apps untereinander ebenfalls (nur bis zum Beenden von Tenbar). Eine App aus dem Startmenü auf die Taskleiste ziehen heftet sie an der Ablagestelle an. Start-Kacheln lassen sich ebenso sortieren, und aus der App-Liste gezogene Apps werden an Start angeheftet.
- Startmenü und Taskleiste haben wie bei Windows 10 getrennte Pin-Listen. Im Startmenü bietet das Kontextmenü „An Start anheften“ und „An Taskleiste anheften“.
- Taskleisten-Pins sind pro Bildschirm getrennt (gespeichert pro Display-UUID). Ein Bildschirm ohne eigene Liste zeigt die bisherigen gemeinsamen Pins, bis dort zum ersten Mal etwas angeheftet, gelöst oder verschoben wird. „An Taskleiste anheften“ im Startmenü wirkt auf die Taskleiste des Bildschirms, auf dem das Startmenü geöffnet ist.
- Startmenü: alphabetische Liste aller Apps, Kacheln der angehefteten Apps und ein Ein/Aus-Menü (Sperren, Energie sparen, Abmelden, Neu starten, Herunterfahren). Die letzten drei fragen vorher nach. Einzelne Einträge (auch „Tenbar beenden“) lassen sich in den Einstellungen unter „Ein/Aus-Menü“ aus- und wieder einblenden. Dort kann der Ein/Aus-Knopf auch eine einzige Aktion direkt ausführen (ohne Menü); alle anderen Einträge werden dabei ausgeschaltet, und sobald einer wieder eingeschaltet wird, zeigt der Knopf wieder das Menü. Dabei schaltet Tenbar „Fenster beim erneuten Anmelden wieder öffnen“ aus, damit nach dem Hochfahren keine Apps wieder geöffnet werden.
- Startmenü-Kacheln pro Bildschirm (Standard) oder auf allen Bildschirmen gleich, umschaltbar per Rechtsklick auf Start → „Einstellungen …“. Ein Bildschirm ohne eigenes Layout startet mit dem gemeinsamen. Beim Wechsel auf „gleich“ gilt das Layout des Bildschirms, auf dem umgeschaltet wird; die eigenen Layouts bleiben für den Rückweg gespeichert.
- Tooltips: Beim Überfahren einer Kachel oder eines Taskleisten-Symbols erscheint nach kurzer Zeit der Name darüber (eigenes Panel, weil `.help` in Tenbars nicht aktivierenden Panels nicht erscheint).
- Gruppen im Startmenü wie bei Windows 10:
  - Überschrift anklicken zum Umbenennen, an der Überschrift ziehen zum Verschieben der Gruppe.
  - Apps auf eine Kachel, eine Überschrift oder freie Fläche einer Gruppe ziehen verschiebt sie in diese Gruppe.
  - „Hierher ziehen für eine neue Gruppe“ legt eine neue Gruppe an.
  - Rechtsklick auf die Überschrift → „Gruppe vom Start lösen“.
  - Leere Gruppen verschwinden automatisch.
  - Bestehende Start-Pins werden einmalig in eine unbenannte Gruppe übernommen.
- Suche im Startmenü: Das Suchfeld hat beim Öffnen sofort den Fokus, also einfach lostippen. Treffer am Namensanfang stehen vor Wortanfängen und Treffern mitten im Namen. Groß-/Kleinschreibung und Akzente werden ignoriert. ↑/↓ wählt, Enter startet, Escape leert erst die Suche und schließt dann das Menü.
- App-Suche (Spotlight-Ersatz nur für Apps): ⌘ Leertaste öffnet auf dem Bildschirm unter dem Mauszeiger ein Suchfeld wie Spotlight, das ausschließlich Programme findet (`/Programme`, `/System/Applications`, `~/Applications`, Dienstprogramme in `/System/Library/CoreServices/Applications`, Finder), keine Dokumente, Kontakte oder Mails. Treffer am Namensanfang, an Wortanfängen (auch „Time“ → FaceTime), über Initialen („vsc“ → Visual Studio Code), mehrere Wortanfänge („mic out“ → Microsoft Outlook) und über den englischen Dateinamen („settings“ → Systemeinstellungen); Treffer mitten im Wort zählen wie bei Spotlight nicht. Der beste Treffer wird grau im Suchfeld vervollständigt („sa|fari — Öffnen“), Tab übernimmt ihn. ↑/↓ wählt, Enter öffnet, ⌘Enter bzw. ⌘R zeigt die App im Finder, Escape leert erst die Suche und schließt dann; Klick daneben oder ein App-Wechsel schließt ebenfalls. Wie Spotlight lernt die Suche: Die zuletzt für eine Eingabe gewählte App steht beim nächsten Mal oben, häufig geöffnete Apps vor selten geöffneten; bei leerer Eingabe stehen die meistgenutzten Apps als Vorschläge darunter. Das Tastenkürzel (⌘, ⌥, ⌃ oder ⌥⌘ Leertaste, oder aus) steht unter „Einstellungen …“ → „App-Suche“. Ist der Spotlight-Kurzbefehl noch aktiv, öffnet ⌘ Leertaste beide Suchen; der Schalter „macOS-Spotlight mit ⌘ Leertaste öffnen“ in denselben Einstellungen schaltet ihn sofort aus und wieder ein (wie Systemeinstellungen → Tastatur → Tastaturkurzbefehle … → Spotlight).
- Startmenü-Größe pro Bildschirm: Die Ecke oben rechts ändert Höhe und Gesamtbreite, die Trennlinie zwischen „Alle Apps“ und „Angeheftet“ verteilt die Breite. Gespeichert wird pro Monitor über die Display-UUID; zurücksetzen per Rechtsklick auf Start. „Alle Apps“ lässt sich pro Monitor ausblenden (oberer Knopf in der linken Leiste des Startmenüs oder „Alle Apps“ in den Einstellungen für alle Bildschirme), dann sind nur die angehefteten Kacheln zu sehen. Der Schieberegler oben rechts (links neben dem Größen-Griff) stellt Schrift- und Symbolgröße pro Monitor ein (80–180 %, Rechtsklick setzt auf 100 % zurück). Der Stift daneben schaltet den Bearbeiten-Modus: Nur dann sind „Gruppe benennen“ und „Hierher ziehen für eine neue Gruppe“ sichtbar. Die Mindesthöhe passt sich an Schriftgröße und sichtbaren Gruppenkopf an, eine Kachelreihe passt immer.
- Fenster erscheinen auf dem Bildschirm, von dem aus sie geöffnet wurden (Startmenü, Klick auf ein Taskleisten-Symbol, „… öffnen“, Untermenü „Neu“): Tenbar wartet bis zu 20 Sekunden auf das neue Fenster der App und verschiebt es dorthin, bei gleicher relativer Position und ggf. verkleinert. Kurz danach auftauchende weitere Fenster (z. B. wiederhergestellte) folgen ebenfalls. Bereits offene Fenster bleiben, wo sie sind.
- Die Fensterliste aktualisiert sich über `AXObserver`- und `NSWorkspace`-Ereignisse statt durch ständige Abfrage. Ein Sicherheitsabgleich läuft alle 5 Sekunden.
- Fenster-IDs bleiben stabil, auch wenn sich ein Titel ändert. Die Reihenfolge bleibt dabei erhalten.

## Aufbau

```
Sources/TenbarCore/   Reine Logik, getestet (Reihenfolge, Anheften, Einstellungen, Geometrie, App-Suche, Energieaktionen)
Sources/Tenbar/       App: WindowTracker (Bedienungshilfen-API), AppCatalog, Taskleisten-Panels, SwiftUI-Ansichten
Tests/                Swift-Testing-Tests für TenbarCore
Resources/Info.plist
build.sh
```

## Entwickeln und bauen

Voraussetzungen: macOS 14 oder neuer und Xcode bzw. die Command Line Tools.

```sh
swift build        # Debug-Build
swift test         # Tests
./build.sh         # Patch-Version + Build-Nummer erhöhen, dist/Tenbar.app (Apple Silicon) + dist/Tenbar-<Version>.zip
./build.sh minor   # bzw. major: entsprechenden Versionsteil erhöhen
```

Die Version in `Resources/Info.plist` wird bei jedem Lauf erhöht; schlägt der Build fehl, wird die Erhöhung zurückgenommen.

Installieren bzw. eine laufende Version ersetzen:

```sh
osascript -e 'quit app "Tenbar"'; rm -rf /Applications/Tenbar.app && cp -R dist/Tenbar.app /Applications/ && open /Applications/Tenbar.app
```

`build.sh` signiert ad hoc. Mit `SIGN_IDENTITY="Developer ID Application: …" ./build.sh` wird stattdessen mit einem eigenen Zertifikat signiert.

## Berechtigungen

- **Bedienungshilfen:** nötig für die Fensterliste. Aktivieren unter Systemeinstellungen → Datenschutz & Sicherheit → Bedienungshilfen.
  Bei Ad-hoc-Signatur ändert sich die Signatur mit jedem Build, deshalb muss der Zugriff nach jedem Neubau neu erteilt werden. Mit einem festen Zertifikat (`SIGN_IDENTITY`) bleibt er erhalten.
- **Automation (System Events):** macOS fragt bei der ersten Energieaktion danach.
- **Automation (Finder):** macOS fragt beim ersten Öffnen oder Entleeren des Papierkorbs danach. Für das Ablegen per Drag & Drop ist keine Freigabe nötig.

## Nächste Ausbaustufen

- Option „Gruppieren, wenn die Taskleiste voll ist“
- Einstellungsfenster (Taskleiste pro Bildschirm, Breiten, Schriftgrößen)
- „Zuletzt verwendet“ im Startmenü

## Lizenz

[PolyForm Noncommercial 1.0.0](LICENSE.md): Nutzen, Ändern und Weitergeben für private, nicht kommerzielle Zwecke ist erlaubt. Kommerzielle Nutzung ist nicht gestattet.
