#!/bin/bash
set -euo pipefail
umask 077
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
createdState=false
createdApp=false
createdAgent=false
rollback() {
    local code=$?
    trap - EXIT
    if [[ $code != 0 ]]; then
        echo "Setup failed. Removing only the items created by this run." >&2
        if $createdAgent; then rm -f "$agent"; fi
        if $createdApp; then rm -rf "$app"; fi
        if $createdState; then
            rm -f "$state/settings.json"
            rmdir "$state" 2>/dev/null || true
        fi
    fi
    exit "$code"
}
trap rollback EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir -m 700 "$state"
createdState=true
printf '%s\n' '{"seconds":60,"keepOpen":true}' > "$state/settings.json"
mkdir "$app"
createdApp=true
ditto build/IdleReview.app "$app"
codesign --verify --strict "$app"
(set -C; : > "$agent")
createdAgent=true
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
trap - EXIT INT TERM
echo "Idle Review installed with Keep Open on. See the IR menu to enable automatic quit."
