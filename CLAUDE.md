# TrainingsZentrale

iPhone-App (ab iOS 17) für Training, Schlaf und Ernährung: SwiftUI, SwiftData, HealthKit, Swift Charts.
Berechnungsregeln und Weg zu TestFlight stehen in `README.md`.

## Zusammenarbeit

- Antworte auf Deutsch und in einfachen Worten. Der Nutzer will sich keine Befehle, Skills oder Agenten merken müssen.
- Prüfe bei jeder Aufgabe selbst, welche vorhandenen Skills und Agenten passen, und nutze sie ohne Aufforderung. Sag kurz, was du genutzt hast.
- Bei Änderungen an `App/HealthService.swift`, `App/SyncEngine.swift`, `App/Models.swift` oder den HealthKit-Einträgen in `project.yml`: vor dem Abschluss den Agenten `health-reviewer` laufen lassen und bestätigte Fehler beheben.
- Kommt eine neue Technik, ein neuer Dienst oder ein neuer Projektbereich dazu: den Skill `claude-automation-recommender` nutzen, falls vorhanden, und nur die wichtigsten Vorschläge nennen. Nicht bei kleinen Änderungen. Vorschläge erst nach Zustimmung umsetzen.

## Feste Regeln

- Kein Server, keine Push-Nachrichten. Alle Daten bleiben auf dem iPhone.
- Texte in der App, Kommentare und Testdaten sind auf Deutsch.
- `Core/` importiert nur Foundation, kein SwiftUI, SwiftData oder HealthKit. Neue Berechnungen gehören dorthin und bekommen einen Test in `Tests/CoreTests.swift`.
- HealthKit-Abfragen und das Schreiben nach Health gehören in `App/HealthService.swift`.
- Fehlende Werte bleiben leer (`nil`). Nichts schätzen oder erfinden, was der Nutzer für gemessen halten könnte.
- Das Xcode-Projekt entsteht mit XcodeGen aus `project.yml`. Keine `.xcodeproj`-Dateien anlegen oder einchecken.
- Ändert sich eine Berechnung, auch den Abschnitt „Berechnungen“ in `README.md` anpassen.
- Schlüssel und Secrets nie in Dateien, Commits oder den Chat schreiben.

## Prüfen

- Logik: `swift test` (braucht eine Swift-Installation).
- Ein Stop-Hook (`.claude/hooks/logik-tests.sh`) führt die Tests von selbst aus, wenn sich `Core/`, `Tests/` oder `Package.swift` geändert haben. Schlagen sie fehl, die Ursache beheben und keine Tests abschalten.
- Ganze App: nur auf einem Mac oder über den GitHub-Ablauf „App bauen“ (`.github/workflows/build.yml`), der bei jedem Push läuft.
- Wurde etwas nicht gebaut oder getestet, das offen sagen.
- „An TestFlight senden“ nur auf ausdrücklichen Wunsch starten.
