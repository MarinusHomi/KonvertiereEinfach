#!/bin/bash
# Installiert „Konvertieren“ für den aktuellen Benutzer (keine Admin-Rechte nötig).
set -e
SRC="$(cd "$(dirname "$0")" && pwd)"
APP="$HOME/Library/Application Support/Konvertieren"
SERV="$HOME/Library/Services"
ARCH="$(uname -m)"   # arm64 (Apple Silicon) oder x86_64 (Intel)

V="$(sed -n 's/^VERSION="\(.*\)"/\1/p' "$SRC/payload/konvertieren.sh")"
echo "Installiere „Konvertieren“ $V …"

# passendes ffmpeg finden: bin/arm64/ffmpeg, bin/x86_64/ffmpeg oder bin/ffmpeg
FF=""
for c in "$SRC/bin/$ARCH/ffmpeg" "$SRC/bin/ffmpeg"; do
  [ -f "$c" ] && { FF="$c"; break; }
done
if [ -z "$FF" ]; then
  osascript -e 'display alert "Konvertieren" message "Im Ordner „bin“ fehlt ffmpeg. Bitte wende dich an die Person, die dir das Tool geschickt hat." as critical' >/dev/null
  exit 1
fi

mkdir -p "$APP" "$SERV"
cp "$FF" "$APP/ffmpeg"
cp "$SRC/payload/konvertieren.sh" "$APP/konvertieren.sh"
chmod +x "$APP/ffmpeg" "$APP/konvertieren.sh"
WF="Datei konvertieren.workflow"
rm -rf "$SERV/Konvertieren.workflow" "$SERV/$WF"   # alte Version heißt noch „Konvertieren“
cp -R "$SRC/payload/$WF" "$SERV/"

# Download-Quarantäne entfernen, sonst blockiert macOS die Dateien
xattr -dr com.apple.quarantine "$APP" "$SERV/$WF" 2>/dev/null || true

# Schnellaktion direkt einschalten (sonst muss man sie in den
# Systemeinstellungen unter Erweiterungen → Finder erst aktivieren)
defaults write pbs NSServicesStatus -dict-add '"(null) - Datei konvertieren - runWorkflowAsService"' \
  '<dict><key>presentation_modes</key><dict><key>ContextMenu</key><true/><key>FinderPreview</key><true/><key>ServicesMenu</key><true/><key>TouchBar</key><false/></dict></dict>' 2>/dev/null || true

# Kontextmenü auffrischen
/System/Library/CoreServices/pbs -update >/dev/null 2>&1 || true

# kurzer Selbsttest
if ! "$APP/ffmpeg" -hide_banner -version >/dev/null 2>&1; then
  osascript -e 'display alert "Konvertieren" message "ffmpeg lässt sich auf diesem Mac nicht starten (falsche Architektur?). Bilder nach JPG/PNG funktionieren trotzdem." as warning' >/dev/null
fi

osascript - "$V" >/dev/null <<'EOF'
on run argv
  display dialog "Fertig! 🎉 (Version " & (item 1 of argv) & ")

Rechtsklick auf ein Bild, Video oder eine Audiodatei → Schnellaktionen → Datei konvertieren.

Dieses Fenster kannst du jetzt schließen." with title "Konvertieren" buttons {"OK"} default button 1
end run
EOF
echo "Fertig. Du kannst das Terminal-Fenster schließen."
