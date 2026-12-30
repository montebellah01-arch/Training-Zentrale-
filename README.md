# TrainingsZentrale

iPhone-App (ab iOS 17) für Training, Schlaf und Ernährung. SwiftUI, SwiftData, HealthKit, Swift Charts.
Keine Push-Nachrichten, kein Server, alle Daten bleiben auf dem iPhone.

## Auf das iPhone bringen, ohne eigenen Mac

1. Den Ordnerinhalt in ein privates GitHub-Repository legen. Der Ablauf „App bauen“ baut und testet die App bei jedem Hochladen auf einem Mac von GitHub.
2. Dem Apple Developer Program beitreten.
3. In App Store Connect eine App anlegen. Kennung: `de.trainingszentrale.app`. Ist sie vergeben, eine eigene wählen und in `project.yml` ändern.
4. In App Store Connect unter Benutzer und Zugriff, Integrationen einen API-Schlüssel mit Admin-Rolle erstellen.
5. Im Repository vier Secrets anlegen: `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (Inhalt der .p8-Datei). Den Schlüssel nie woanders einfügen.
6. „App bauen“ von Hand starten und „An TestFlight senden“ anhaken. Danach die App am iPhone über TestFlight laden.

Mit Mac: `brew install xcodegen && xcodegen`, dann `TrainingsZentrale.xcodeproj` öffnen.

## Aufbau

- `Core/`: Logik ohne Apple-Bibliotheken. Test mit `swift test`.
- `App/HealthService.swift`: Lesen und Schreiben in Apple Health.
- `App/SyncEngine.swift`: Abgleich im Hintergrund, Zuordnung der Watch-Trainings, Übernahme aus der Web-App.
- `App/*View.swift`: Oberfläche.

## Berechnungen

- **Erholungsindex (0 bis 100):** Apple Health hat keinen fertigen Wert. 50 % HRV und 25 % Ruhepuls gegen den eigenen Schnitt der letzten 30 Tage, 25 % Schlaf gegen das Ziel. Braucht 5 Tage mit Werten. Kein medizinischer Wert.
- **Bewertung (1 bis 10):** Dauer mal Intensität nach Puls. Ohne Puls keine Bewertung.
- **Zuordnung:** gleiche Trainingsart und zeitliche Überschneidung, sonst Beginn höchstens 45 Minuten auseinander.
- **Feedback:** ab 19 Uhr, 90 bis 110 % gelten bei Kalorien, Kohlenhydraten und Fett als Ziel erreicht, bei Eiweiß und Wasser ab 90 %.
