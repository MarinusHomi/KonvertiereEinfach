#!/bin/bash
# Installiert „Datei konvertieren“ direkt von GitHub (immer die neueste Version).
#
#   curl -fsSL https://raw.githubusercontent.com/MarinusHomi/KonvertiereEinfach/main/install.sh | bash
#
# Lädt Konvertieren.zip aus dem neuesten Release in einen Temp-Ordner, entpackt
# es und startet den normalen Installer. Per curl geladene Dateien bekommen von
# macOS keine Download-Markierung (Quarantäne) → keine Gatekeeper-Warnung.
# Alles steht in einer Funktion, damit bei einem abgebrochenen Download nichts
# Halbes ausgeführt wird.

main() {
  set -e
  local repo="MarinusHomi/KonvertiereEinfach"
  local url="https://github.com/$repo/releases/latest/download/Konvertieren.zip"

  if [ "$(uname -s)" != Darwin ]; then
    echo "„Datei konvertieren“ gibt es nur für den Mac."; exit 1
  fi

  local tmp; tmp="$(mktemp -d "${TMPDIR:-/tmp}/konvertieren-install.XXXXXX")"
  trap 'rm -rf "$tmp"' EXIT

  echo "Lade „Datei konvertieren“ herunter …"
  if ! curl -fL --progress-bar "$url" -o "$tmp/Konvertieren.zip"; then
    echo "Der Download hat nicht geklappt. Bitte Internetverbindung prüfen und nochmal versuchen."
    exit 1
  fi
  ditto -x -k "$tmp/Konvertieren.zip" "$tmp"
  bash "$tmp/Konvertieren/Installieren.command" </dev/null
}

main "$@"
