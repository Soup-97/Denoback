# Denoback

Live-Hintergründe für macOS – Videos und Bilder als Schreibtischhintergrund, gesteuert über die Menüleiste.

## Was Version 0.1 kann

- Videos (mp4, mov, …) als Hintergrund in Endlosschleife, Bilder über den normalen System-Hintergrund
- Mehrere Bildschirme: alle gleich oder jeder einzeln
- Läuft auf allen Spaces, unter den Schreibtisch-Symbolen, klickt nicht dazwischen
- Spart Energie: pausiert bei Ruhezustand, wenn der Schreibtisch verdeckt ist (z. B. Vollbild-Apps) und optional im Akkubetrieb
- Setzt automatisch ein Standbild des Videos als System-Hintergrund (passt in Mission Control und beim Space-Wechsel)
- **Bibliothek-Fenster** mit Vorschaubildern: Dateien oder ganze Ordner hineinziehen, Klick setzt den Hintergrund, Rechtsklick für einzelne Bildschirme, Finder und Entfernen
- Zuletzt verwendet, Ton an/aus, Skalierung (Füllen/Einpassen), Start bei Anmeldung
- Datei aufs App-Symbol ziehen oder `open -a Denoback video.mp4`

## Bauen

```bash
./scripts/build-app.sh
open build/Denoback.app
```

Voraussetzung: Xcode bzw. Command Line Tools (Swift 6), macOS 14+.

## Aufbau

| Datei | Aufgabe |
| --- | --- |
| `AppDelegate.swift` | Menüleisten-Symbol, Menüs, Bibliothek öffnen |
| `LibraryWindow.swift` | Bibliothek-Fenster (SwiftUI) |
| `Thumbnails.swift` | Vorschaubilder über Quick Look |
| `WallpaperManager.swift` | Zuordnung Bildschirm → Hintergrund, Pausen-Logik |
| `WallpaperWindow.swift` | Fenster auf Schreibtisch-Ebene mit Video-Player |
| `Settings.swift` | Einstellungen (gespeichert in UserDefaults) |
| `PowerMonitor.swift` | Erkennt Akkubetrieb |
