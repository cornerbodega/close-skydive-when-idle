#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
label=local.skydive.idlereview
case "${1:-}" in
  --stage) home=$(mktemp -d "$PWD/build/Stage Home.XXXXXXXX") ;;
  "") home="$HOME"
      if [[ $EUID == 0 ]]; then echo "Run as your login user without sudo." >&2; exit 1; fi
      if launchctl print "gui/$UID/$label" >/dev/null 2>&1; then
          echo "Idle Review is already registered. See README for upgrading." >&2
          exit 1
      fi ;;
  *) echo "Usage: bash install.sh [--stage]" >&2; exit 2 ;;
esac
app="$home/Applications/IdleReview.app"
state="$home/Library/Application Support/IdleReview"
agent="$home/Library/LaunchAgents/$label.plist"
for path in "$app" "$agent" "$state"; do
    if [[ -e "$path" || -L "$path" ]]; then
        echo "Refusing to overwrite $path" >&2
        exit 1
    fi
done
codesign --verify --strict build/IdleReview.app
mkdir -p "$home/Applications" "$home/Library/LaunchAgents" "$home/Library/Application Support"
mkdir -m 700 "$state"
printf '%s\n' '{"seconds":60,"keepOpen":true}' > "$state/settings.json"
ditto build/IdleReview.app "$app"
codesign --verify --strict "$app"
plutil -create xml1 "$agent"
plutil -insert Label -string "$label" "$agent"
plutil -insert ProgramArguments -json '["/usr/bin/open","-g","-W"]' "$agent"
plutil -insert ProgramArguments.3 -string "$app" "$agent"
plutil -insert LimitLoadToSessionType -string Aqua "$agent"
plutil -insert RunAtLoad -bool YES "$agent"
plutil -lint "$agent"
[[ "$(plutil -extract ProgramArguments.3 raw "$agent")" == "$app" ]]
if [[ ${1:-} == --stage ]]; then
    echo "Staged only. No app launched or service registered."
    exit 0
fi
launchctl bootstrap "gui/$UID" "$agent"
echo "Idle Review installed with Keep Open on. See the IR menu to enable automatic quit."
