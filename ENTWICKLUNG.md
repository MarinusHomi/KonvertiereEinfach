# Weiterentwickeln & neue Version veröffentlichen

## Aufbau
- `payload/konvertieren.sh` – die gesamte Logik (Formatauswahl, Presets, Dialoge via `osascript`). Kompatibel mit `/bin/bash` 3.2.
- `payload/Datei konvertieren.workflow/` – Automator-Schnellaktion, ruft nur `konvertieren.sh "$@"` auf
- `Installieren.command` / `Deinstallieren.command` – kopieren nach `~/Library/Application Support/Konvertieren/` und `~/Library/Services/`
- `install.sh` – Online-Installation: lädt `Konvertieren.zip` aus dem neuesten Release und startet den Installer
- `release.sh` – baut `dist/Konvertieren.zip`
- `bin/` – ffmpeg (nicht im Repository, nur im Release-ZIP)

## ffmpeg besorgen (einmalig)
1. Statische macOS-Build laden, z. B. von https://ffmpeg.martin-riedl.de (Apple Silicon, notarisiert).
2. Als `bin/arm64/ffmpeg` ablegen (optional `bin/x86_64/ffmpeg` für Intel-Macs).
3. Prüfen: `./bin/arm64/ffmpeg -hide_banner -encoders | grep -E "libx264|libmp3lame|libwebp|prores_ks"` – alle vier sollten auftauchen.

## Testen ohne Dialog
```bash
KONVERTIEREN_AUSWAHL="MP4|720p|||" bash payload/konvertieren.sh datei.mov
```
Felder: `Format|Stufe|Breite|Höhe|MaxBytes|Start|Ende|OhneTon|OhneMeta`, z. B. `"MP4|Originalgröße||||5|15|1|"` (5–15 s, ohne Ton) oder `"JPG|Originalgröße|||||||1"` (Metadaten entfernen). Hinweise landen dann nur im Protokoll `~/Library/Logs/Konvertieren.log`.

## Neue Version veröffentlichen
1. `VERSION=` oben in `payload/konvertieren.sh` erhöhen.
2. Änderungen committen und pushen.
3. `bash release.sh` – baut `dist/Konvertieren.zip` und öffnet die GitHub-Seite für ein neues Release.
4. Dort Tag `vX.Y` und Titel prüfen, `dist/Konvertieren.zip` hineinziehen, **Publish release**.

Alle bekommen die neue Version, sobald sie die Installationszeile nochmal ausführen. Die Datei im Release muss genau `Konvertieren.zip` heißen.
