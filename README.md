# Datei konvertieren – Rechtsklick-Konverter für den Mac

Rechtsklick auf eine Datei → **Schnellaktionen → Datei konvertieren** → Format und Qualität wählen → fertig.
Die neue Datei landet im selben Ordner und wird im Finder markiert, das Original bleibt unangetastet. Mehrere Dateien gleichzeitig gehen auch – viele Fotos werden dabei parallel umgewandelt. Der Dialog merkt sich Format und Qualität, die du zuletzt gewählt hast (getrennt für Bilder, Videos und Audio).

Für alle, die ab und zu ein Video, Bild oder eine Audiodatei umwandeln müssen und kein eigenes Programm dafür haben. Läuft auf Macs mit Apple-Chip (M1, M2, M3 …), braucht keine Admin-Rechte und kein Homebrew.

## Installieren

1. Programm **Terminal** öffnen (Cmd + Leertaste, „Terminal“ tippen, Enter).
2. Diese Zeile hineinkopieren und Enter drücken:
   ```bash
   curl -fsSL https://raw.githubusercontent.com/MarinusHomi/KonvertiereEinfach/main/install.sh | bash
   ```
3. Ein Fenster meldet „Fertig! 🎉“. Das Terminal kann zu.

Ab jetzt: Rechtsklick auf eine Datei → **Schnellaktionen → Datei konvertieren**.
Beim ersten Mal fragt macOS evtl., ob auf „Schreibtisch“ oder „Downloads“ zugegriffen werden darf → **Erlauben**.

**Update:** dieselbe Zeile nochmal ausführen.

**Deinstallieren:**
```bash
curl -fsSL https://raw.githubusercontent.com/MarinusHomi/KonvertiereEinfach/main/Deinstallieren.command | bash
```

<details>
<summary>Installieren ohne Terminal (ZIP)</summary>

1. Unter [Releases](https://github.com/MarinusHomi/KonvertiereEinfach/releases/latest) `Konvertieren.zip` herunterladen und per Doppelklick entpacken.
2. **„Installieren.command“ doppelklicken.** macOS sagt, die Datei wurde nicht geöffnet → **„Fertig“** klicken (nicht „In den Papierkorb“).
3. **Systemeinstellungen → Datenschutz & Sicherheit**, ganz nach unten → bei „Installieren.command“ **„Dennoch öffnen“** → noch mal **„Dennoch öffnen“** und mit Passwort/Touch ID bestätigen.

Die Warnung kommt, weil das Tool nicht von Apple signiert ist. Über die Terminal-Zeile oben gibt es sie nicht.
</details>

## Was geht

| Ausgangsdatei | Format → Qualität |
|---|---|
| **Video** (MOV, MP4, MKV, MXF, WebM …) | MP4 → Originalgröße / 1080p / 720p / 360p · MOV → ProRes 422 / 422 HQ / 422 LT · GIF → 640 / 480 / 320 px (lange Seite) · MP3 → 320 / 192 / 128 kbit/s · WAV → 24 / 16 bit (MP3/WAV = nur Ton) · JPG / PNG → Standbild aus der Mitte / vom Anfang / vom Ende oder zu einem bestimmten Zeitpunkt |
| **Animiertes GIF** | MP4 → Originalgröße / 1080p / 720p / 360p · GIF → 640 / 480 / 320 px (zum Verkleinern) · JPG / PNG → Standbild |
| **Bild** (HEIC, AVIF, WebP, PNG, JPG, TIFF …) | JPG / PNG / WebP → Originalgröße / Groß 2560 px / Mittel 1920 px / Klein 1080 px – oder „Bildgröße ändern“ mit eigener max. Breite × Höhe |
| **Audio** (WAV, MP3, M4A, FLAC, AIFF …) | MP3 → 320 / 192 / 128 kbit/s · WAV → 24 / 16 bit · M4A → 256 / 128 kbit/s · AAC → 256 / 128 kbit/s |

Bei Bildern und Audio kann man auch das gleiche Format wählen – z. B. JPG → JPG, um Fotos zu komprimieren, zu verkleinern oder Metadaten zu entfernen. Bei Videos geht MP4 → MP4 und GIF → GIF.

**Häkchen im Dialog**
- **Maximale Dateigröße** (MP4, GIF, MP3, M4A, AAC, JPG, PNG, WebP): Das Tool senkt Bitrate bzw. Qualität und verkleinert notfalls die Pixel. Klappt es nicht ganz, wird die Datei trotzdem gespeichert und es gibt einen Hinweis.
- **Kürzen** (Video und Audio): Start und/oder Ende angeben, z. B. `0:05` bis `0:15` (auch `75` oder `1:02:03` geht). Bei Standbildern heißt es „Bestimmter Zeitpunkt“.
- **Ohne Ton** (MP4, MOV): Tonspur weglassen, z. B. für Website- oder Social-Loops.
- **Bildgröße ändern** (Bilder): max. Breite und/oder Höhe, Seitenverhältnis bleibt, es wird nur verkleinert.
- **Metadaten entfernen** (Bilder): löscht Aufnahmeort (GPS), Kameradaten und Datum. Die Drehung bleibt richtig.

**Gut zu wissen**
- **HDR-Videos vom iPhone** werden nach MP4, GIF und JPG/PNG automatisch so umgerechnet, dass die Farben wie auf dem iPhone aussehen. ProRes (MOV) behält HDR für den Schnitt.
- Dauert es länger als eine Sekunde, zeigt ein kleines Fenster den **Fortschritt** – dort kann man auch **abbrechen** (es bleibt keine halbe Datei liegen).
- **Dateinamen:** `_720p`, `_prores_hq`, `_1080x810`, `_gekürzt`, `_ohne_ton`, `_bild_0-05` usw. Gibt es den Namen schon, wird „ 2“, „ 3“ … angehängt.
- **GIFs** spielen in Apple-Programmen (Vorschau, Finder, Keynote) bei großen Dateien etwas langsamer ab als im Browser. Für längere Clips ist MP4 besser.
- **Animierte WebPs** als Quelle: Es wird nur das erste Bild übernommen.

## Falls „Datei konvertieren“ nicht im Rechtsklick-Menü erscheint

1. **Systemeinstellungen → Allgemein → Anmeldeobjekte & Erweiterungen → Finder** und dort „Datei konvertieren“ einschalten. (Der Installer macht das eigentlich automatisch.) Achtung: „Bild konvertieren“ und „… codieren“ sind Apples eigene Schnellaktionen, nicht dieses Tool.
2. Hilft das nicht: Automator öffnen → **Neues Dokument → Schnellaktion** → „Arbeitsablauf empfängt: **Dateien oder Ordner** in **Finder**“ → Aktion **„Shell-Skript ausführen“** hineinziehen → „Eingabe übergeben: **als Argumente**“ → Inhalt ersetzen durch
   ```
   "$HOME/Library/Application Support/Konvertieren/konvertieren.sh" "$@"
   ```
   → Speichern als „Datei konvertieren“.

**Wo liegt was?** `~/Library/Application Support/Konvertieren/` (Skript + ffmpeg) und `~/Library/Services/Datei konvertieren.workflow`.
**Protokoll bei Fehlern:** `~/Library/Logs/Konvertieren.log`

## Technik & Lizenz

Bilder laufen über das macOS-eigene `sips` und ImageIO, alles andere über das mitgelieferte [ffmpeg](FFMPEG-LIZENZ.md). Die gesamte Logik steht in [`payload/konvertieren.sh`](payload/konvertieren.sh), Hinweise zum Weiterentwickeln in [ENTWICKLUNG.md](ENTWICKLUNG.md).

Die Skripte stehen unter der [MIT-Lizenz](LICENSE). ffmpeg steht unter der GPLv3, siehe [FFMPEG-LIZENZ.md](FFMPEG-LIZENZ.md).
