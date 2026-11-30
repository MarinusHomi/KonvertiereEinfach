#!/bin/bash
# Entfernt „Konvertieren“ wieder vollständig.
rm -rf "$HOME/Library/Application Support/Konvertieren" "$HOME/Library/Services/Konvertieren.workflow" "$HOME/Library/Services/Datei konvertieren.workflow"
rm -f "$HOME/Library/Logs/Konvertieren.log"
/System/Library/CoreServices/pbs -update >/dev/null 2>&1 || true
osascript -e 'display dialog "„Konvertieren“ wurde entfernt." with title "Konvertieren" buttons {"OK"} default button 1' >/dev/null
echo "Entfernt. Du kannst das Terminal-Fenster schließen."
