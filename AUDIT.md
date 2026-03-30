# sgShare Desktop Audit

Stand: aktuelle Workspace-Version

## Kurzfazit

Die App ist funktional bereits relativ weit: Upload, Reveal, Delete, lokale History, Status-Übersicht und Settings sind vorhanden. Die größten offenen Themen liegen nicht mehr bei einzelnen Features, sondern bei Sicherheitsmodell, Architekturgrenzen, Persistenzqualität und Konsistenz der UX.

## Priorität A

### 1. Geheimnisse werden lokal im Klartext gespeichert

- Betroffene Stellen:
  - `sgshare_desktop/ShareAppModel.swift`
  - `sgshare_desktop/ShareModels.swift`
  - `sgshare_desktop/SettingsView.swift`
  - `sgshare_desktop/ContentView.swift`
- Problem:
  - API-Key liegt in `UserDefaults`.
  - Secret-Passwörter werden im lokalen Verlauf gespeichert.
  - Tokens und Delete-Tokens werden lokal persistiert und aktuell auch im Markdown-Export ausgegeben.
- Risiko:
  - Lokale Kompromittierung führt direkt zu Secret-Zugriff oder Secret-Löschung.
  - Die App unterläuft damit teilweise den Sicherheitsanspruch des Dienstes.
- Verbesserung:
  - API-Key in den macOS Keychain verschieben.
  - Passwörter standardmäßig nicht persistent speichern.
  - Delete-Token nur speichern, wenn der Lösch-Flow wirklich benötigt wird.
  - Markdown-Export in einen sicheren und einen vollständigen Modus trennen.

### 2. `ShareAppModel` ist ein God Object

- Betroffene Stelle:
  - `sgshare_desktop/ShareAppModel.swift`
- Problem:
  - Netzwerk, Persistenz, Dateiexport, Dialoge, Statuslogik, lokale Mutation und View-State liegen in einer Klasse.
- Risiko:
  - Änderungen werden teuer und fehleranfällig.
  - Testbarkeit ist schwach.
  - UI- und Datenlogik sind unnötig gekoppelt.
- Verbesserung:
  - Aufteilen in:
    - `ShareSettingsStore`
    - `ShareHistoryStore`
    - `ShareSyncService`
    - `ShareExportService`
    - `ShareViewState`

### 3. Sicherheitsrelevante Aktionen hängen an lokalem Exportmodell

- Betroffene Stellen:
  - `sgshare_desktop/ContentView.swift`
  - `sgshare_desktop/ShareModels.swift`
- Problem:
  - Die Detailseite arbeitet mit Secret-ID, Share-Token, Delete-Token und lokal gespeichertem Passwort in einer gemeinsamen UX.
- Risiko:
  - Tokens werden zu leicht kopiert, exportiert oder weitergegeben.
  - Trennung zwischen „teilen“ und „administrieren/löschen“ ist nicht sauber.
- Verbesserung:
  - Delete-Operationen in einen separaten Admin-Bereich verschieben.
  - Export/Share standardmäßig ohne Delete-Token und ohne lokale Passworthinweise.

## Priorität B

### 4. Persistenzmodell ist funktional, aber nicht robust genug

- Betroffene Stellen:
  - `sgshare_desktop/ShareAppModel.swift`
  - `sgshare_desktop/ShareModels.swift`
- Problem:
  - `history.json`, `history.csv` und Secret-Einzeldateien werden parallel gepflegt.
  - Es gibt keine Versionierung des Speicherformats.
  - Fehlerpfade arbeiten häufig mit `try?`, wodurch Defekte still werden können.
- Risiko:
  - Inkonsistente lokale Datenbestände.
  - Schwierige Migration bei künftigen Modelländerungen.
- Verbesserung:
  - Eigenes versioniertes Storage-Format.
  - Zentrales Migrationskonzept.
  - Persistenzfehler explizit loggen und sichtbar machen.

### 5. History-Sync skaliert schlecht

- Betroffene Stelle:
  - `sgshare_desktop/ShareAppModel.swift`
- Problem:
  - `syncLocalHistoryWithServer()` lädt pro aktivem Secret separat die History.
- Risiko:
  - N+1-Request-Verhalten.
  - Langsame Synchronisierung bei vielen Einträgen.
  - Teilfehler sind schwer nachvollziehbar.
- Verbesserung:
  - Prüfen, ob der Server ein globales History-Inkrement oder Paging anbietet.
  - Falls nicht: Task-Gruppen, Rate-Limit-Handling und sichtbare Sync-Statistik ergänzen.

### 6. Statuslogik hängt zu stark an Audit-History

- Betroffene Stelle:
  - `sgshare_desktop/ShareModels.swift`
- Problem:
  - `ShareRecord.status` wird aus dem letzten History-Event abgeleitet.
  - Ohne History bleibt ein Secret „aktiv“, auch wenn `expiresAt` längst überschritten ist.
- Risiko:
  - Falsche Statusanzeige.
  - UX-Vertrauen sinkt.
- Verbesserung:
  - `expiresAt` zusätzlich in die lokale Statusberechnung einbeziehen.
  - Lokale Zustände unterscheiden zwischen:
    - `unknown`
    - `active`
    - `expired_local`
    - `deleted_remote`

### 7. API-Client lädt Dateien vollständig in den Speicher

- Betroffene Stelle:
  - `sgshare_desktop/ShareAPIClient.swift`
- Problem:
  - Multipart-Upload liest jede Datei komplett mit `Data(contentsOf:)`.
- Risiko:
  - Hoher Speicherverbrauch bei großen Anhängen.
  - Schlechtere Stabilität.
- Verbesserung:
  - Streaming-Upload oder temporäre Multipart-Datei verwenden.
  - Zusätzlich Größenlimits und Preflight-Checks anzeigen.

## Priorität C

### 8. UI ist verbessert, aber noch nicht als Systemfamilie geschlossen

- Betroffene Stellen:
  - `sgshare_desktop/ContentView.swift`
  - `sgshare_desktop/ComposeShareView.swift`
  - `sgshare_desktop/SecretDownloadView.swift`
  - `sgshare_desktop/SettingsView.swift`
  - `sgshare_desktop/StatusOverviewView.swift`
- Problem:
  - Es gibt mehrere visuelle Richtungen gleichzeitig:
    - Karten-UI
    - klassische GroupBox/Form
    - Menüleisten-Utility
    - Status-Dashboard
- Risiko:
  - App wirkt nicht aus einem Guss.
- Verbesserung:
  - Eine klare UI-Linie festlegen:
    - Standard-macOS-Form/Inspector
    - oder Dashboard/Card-Ansatz
  - Danach Typografie, Abstände, Sektionstitel und Primäraktionen vereinheitlichen.

### 9. Gemischte Sprache und Benennung

- Betroffene Stellen:
  - verteilt über alle Views und Modelle
- Problem:
  - Deutsche UI, englische Export-Keys, teils englische Statusnamen, gemischte Toolbar-Namen (`Upload`/`Download` vs. `Abrufen`).
- Risiko:
  - Uneinheitliche UX und schwerer verständliche Domäne.
- Verbesserung:
  - Entweder vollständige deutsche UI mit sauberen Export-Key-Konventionen
  - oder bewusst zweisprachig, aber dann systematisch.

### 10. AppKit und SwiftUI sind unnötig vermischt

- Betroffene Stellen:
  - `sgshare_desktop/ShareAppModel.swift`
  - `sgshare_desktop/ContentView.swift`
- Problem:
  - `NSOpenPanel`, `NSPasteboard`, `NSWorkspace` und andere AppKit-Aufrufe sind quer in Modell und Views verteilt.
- Risiko:
  - Schwerer testbar.
  - Erhöht Kopplung an Desktop-UI.
- Verbesserung:
  - AppKit-Zugriffe in kleine Adapter kapseln:
    - `ClipboardService`
    - `FileDialogService`
    - `ExternalLinkService`

## Test- und Qualitätslücken

### 11. Tests decken die kritischsten Risiken noch nicht ab

- Problem:
  - Besonders schwach abgesichert sind:
    - Storage-Migration
    - History-Decoding
    - Statusableitung
    - Delete-Flow
    - Export-Inhalte
- Verbesserung:
  - Zuerst Unit-Tests für:
    - `ShareRecord.status`
    - `AuditLogEntry`-Decoding
    - History-Migration
    - URL-/Link-Parsing
    - Export-Content

## Empfohlene nächste Schritte

### Sprint 1

- API-Key in Keychain verschieben.
- Passwörter/Delete-Tokens nicht mehr standardmäßig persistent speichern.
- Export auf sichere Standardvariante reduzieren.
- Statusberechnung mit `expiresAt` ergänzen.

### Sprint 2

- `ShareAppModel` in Services zerlegen.
- Persistenz versionieren.
- Sync-Strategie überarbeiten.

### Sprint 3

- UI-Linie vereinheitlichen.
- Tests für Kernlogik und Migration ergänzen.

## Positiv bereits gelöst

- History-Format vom Server wird flexibel dekodiert.
- Lokale History und CSV-/JSON-Export existieren bereits.
- Status-Übersicht gibt eine nützliche operative Sicht.
- Netzwerkfehler werden nutzerfreundlicher übersetzt als in vielen frühen Prototypen.
