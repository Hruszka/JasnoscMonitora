#!/bin/zsh
# Instalacja: ./install.sh [--claude]   (--claude dodaje ramkę dla Claude Code)
set -e
cd "$(dirname "$0")"
[[ $(uname -m) == arm64 ]] || { echo "Potrzebny Mac z Apple Silicon (M1 lub nowszy)."; exit 1; }
xcrun -f swiftc >/dev/null 2>&1 || { echo "Najpierw zainstaluj narzędzia Apple: xcode-select --install"; exit 1; }
ID=io.github.hruszka.jasnoscmonitora
APP=~/Applications/Jasność\ monitora.app
AGENT=~/Library/LaunchAgents/$ID.plist
./build.sh
python3 kolory/generuj.py ~/Library/ColorSync/Profiles
mkdir -p ~/Library/LaunchAgents
cat > "$AGENT" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$ID</string>
<key>ProgramArguments</key><array><string>/usr/bin/open</string><string>-a</string><string>$APP</string></array>
<key>RunAtLoad</key><true/>
</dict></plist>
P
pkill -f 'MacOS/JasnoscMonitora$' && sleep 1 || true
launchctl bootout gui/$UID/$ID 2>/dev/null || true
launchctl bootstrap gui/$UID "$AGENT"
[[ "$1" == --claude ]] && python3 claude-hooki.py
echo "Gotowe. Ikona słońca pojawi się w pasku menu, gdy monitor jest podłączony."
