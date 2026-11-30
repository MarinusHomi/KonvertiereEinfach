#!/bin/bash
# Baut dist/Konvertieren.zip für ein neues Release (nur für dich als Entwickler:in).
#
#   bash release.sh
#
# Danach das ZIP auf GitHub als Release hochladen (die Seite öffnet sich von selbst).
# Der Name „Konvertieren.zip“ muss so bleiben – install.sh lädt genau diese Datei.
set -e
cd "$(dirname "$0")"

V="$(sed -n 's/^VERSION="\(.*\)"/\1/p' payload/konvertieren.sh)"
[ -n "$V" ] || { echo "VERSION in payload/konvertieren.sh nicht gefunden"; exit 1; }
[ -x bin/arm64/ffmpeg ] || { echo "bin/arm64/ffmpeg fehlt – siehe ENTWICKLUNG.md"; exit 1; }

S="$(mktemp -d)"; trap 'rm -rf "$S"' EXIT
D="$S/Konvertieren"; mkdir -p "$D/bin"
cp -R payload Installieren.command Deinstallieren.command README.md LICENSE FFMPEG-LIZENZ.md "$D/"
cp -R bin/arm64 "$D/bin/"
[ -x bin/x86_64/ffmpeg ] && cp -R bin/x86_64 "$D/bin/"
find "$D" -name .DS_Store -delete

mkdir -p dist; rm -f dist/Konvertieren.zip
ditto -c -k --norsrc --noextattr --keepParent "$D" dist/Konvertieren.zip   # ohne macOS-Zusatzdateien (._*)
echo "Fertig: dist/Konvertieren.zip ($(du -h dist/Konvertieren.zip | cut -f1)), Version $V"
echo
echo "Jetzt auf GitHub: Tag „v$V“, Titel „Version $V“, dist/Konvertieren.zip hineinziehen, „Publish release“."
open "https://github.com/MarinusHomi/KonvertiereEinfach/releases/new?tag=v$V&title=Version%20$V" 2>/dev/null || true
