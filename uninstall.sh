#!/bin/zsh
# Przywraca ustawienia monitora i usuwa apkę. Folder z kodem zostaje.
cd "$(dirname "$0")"
ID=io.github.hruszka.jasnoscmonitora
APP=~/Applications/Jasność\ monitora.app
pkill -f 'MacOS/JasnoscMonitora$'; sleep 1
B="$APP/Contents/MacOS/JasnoscMonitora"
if [[ -x "$B" ]]; then
  "$B" --profil systemowy >/dev/null
  "$B" --przywroc || { [[ "$1" == --mimo-to ]] || { echo "Podłącz monitor, żeby przywrócić jego ustawienia, i spróbuj ponownie. Bez przywracania: ./uninstall.sh --mimo-to"; open -a "$APP"; exit 1; }; }
fi
launchctl bootout gui/$UID/$ID 2>/dev/null
rm -rf "$APP" ~/Library/LaunchAgents/$ID.plist ~/Library/ColorSync/Profiles/T24i-10-{OLED,jak-Mac}.icc ~/Library/Application\ Support/JasnoscMonitora
defaults delete $ID 2>/dev/null
python3 claude-hooki.py --usun
echo "Usunięte."
