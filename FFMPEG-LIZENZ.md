# ffmpeg – Lizenzhinweis

Im Download (`Konvertieren.zip`, Ordner `bin/`) ist das Programm **ffmpeg** enthalten.
Es ist nicht Teil dieses Projekts, sondern wird unverändert mitgeliefert.

- **Programm:** FFmpeg 9.1, statische macOS-Build von Martin Riedl – https://ffmpeg.martin-riedl.de
- **Lizenz:** GNU General Public License, Version 3 oder neuer (GPLv3+) – https://www.gnu.org/licenses/gpl-3.0.html
  (ffmpeg ist mit `--enable-gpl --enable-version3` gebaut, u. a. mit libx264, libx265, libmp3lame, libwebp, libzimg)
- **Quellcode von FFmpeg:** https://ffmpeg.org/download.html und https://git.ffmpeg.org/ffmpeg.git
- **Build-Informationen:** `ffmpeg -buildconf` zeigt die genaue Konfiguration

Die Skripte dieses Projekts (alles außer ffmpeg) stehen unter der MIT-Lizenz, siehe `LICENSE`.
Sie rufen ffmpeg nur als eigenständiges Programm auf.
