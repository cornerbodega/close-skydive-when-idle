#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")"
if [[ -z ${IDLE_PROGRESS_DIR:-} && ${1:-} != --stage ]]; then
    exec /bin/bash progress.sh --run /bin/bash install.sh "$@"
fi
token=""
label=local.skydive.idlereview
phase() { /bin/bash progress.sh "$1"; }
check_quit() {
    phase 'Checking a 30-second simulated deadline and normal exit of a disposable app'
    make -s test-quit
    echo 'Disposable app quit confirmed. Live Skydive exit remains unverified. Run make verify to observe it.'
}
begin_setup() {
    token=$(uuidgen | tr '[:lower:]' '[:upper:]')
    (set -C; printf '%s' "$token" > "$state/setup-id") || {
        echo 'Cannot create setup-id. Check for another installation in progress.' >&2
        return 1
    }
}
clear_setup() {
    if [[ -n ${token:-} && -f "$state/setup-id" && $(cat "$state/setup-id") == "$token" ]]; then
        rm -f "$state/setup-id"
    fi
}
finish_setup() {
    phase 'Waiting for the installed helper and its microphone permission report'
    local outcome=0
    /bin/bash control.sh wait "$token" || outcome=$?
    phase 'Confirming the login job is registered'
    launchctl print "gui/$UID/$label" >/dev/null || {
        echo 'Could not confirm login registration. Check Login Items in System Settings.' >&2
        return 1
    }
    echo 'Installation and login registration confirmed.'
    case "$outcome" in
        0) echo 'Audio check passed. Use make verify to observe another Skydive session.' ;;
        2) echo 'Monitoring remains stopped by preference.' ;;
        3) echo 'Automatic exit remains unverified.' ;;
        *) echo 'Monitoring readiness unconfirmed. Run make status.' >&2; return 1 ;;
    esac
}
update_app() {
    phase 'Checking the existing helper, saved settings and login job'
    [[ -d "$app" && ! -L "$app" && -d "$state" && ! -L "$state" &&
       -f "$state/settings.json" && ! -L "$state/settings.json" &&
       -f "$agent" && ! -L "$agent" &&
       $(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist") == "$label" &&
       $(plutil -extract Label raw "$agent") == "$label" &&
       $(plutil -extract ProgramArguments.3 raw "$agent") == "$app" ]] || {
        echo 'Expected Idle Review installation not found. Leaving files unchanged.' >&2
        exit 1
    }
    launchctl print "gui/$UID/$label" >/dev/null || {
        echo 'Existing login job is not registered. Check Login Items before updating.' >&2
        exit 1
    }
    phase 'Building the replacement helper with the local SDK'
    make -s all
    check_quit
    version=$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")
    if [[ -z ${INTERVAL:-} && $version =~ ^[1-5]$ && $(plutil -extract seconds raw "$state/settings.json") == 60 ]]; then
        echo 'Migrating the previous 60s interval to 30s. Use make interval INTERVAL=60 to restore it.'
        export INTERVAL=30
    fi
    if [[ -n ${INTERVAL:-} ]]; then /bin/bash control.sh validate; fi
    phase 'Staging and verifying the replacement before stopping Idle Review'
    backup=$(mktemp -d "$home/Applications/.IdleReview-update.XXXXXXXX")
    ditto build/IdleReview.app "$backup/new.app"
    codesign --verify --strict "$backup/new.app"
    begin_setup
    trap clear_setup EXIT
    phase 'Requesting a normal quit of the installed Idle Review helper only'
    build/IdleReview.app/Contents/MacOS/IdleReview --stop-helper
    cp "$state/settings.json" "$backup/settings.json"
    if [[ -n ${INTERVAL:-} ]]; then /bin/bash control.sh save; fi
    phase 'Replacing Idle Review and retaining the previous bundle'
    mv "$app" "$backup/previous.bundle"
    if ! mv "$backup/new.app" "$app"; then
        mv "$backup/previous.bundle" "$app"
        echo 'Restored the previous app. Use make start to reopen it.' >&2
        exit 1
    fi
    echo "Previous app saved at $backup/previous.bundle"
    phase 'Starting the updated helper with your existing settings'
    open "$app"
    finish_setup
}
phase 'Checking for an existing installation and login job'
case "${1:-}" in
  --stage) home=$(mktemp -d "$PWD/build/Stage Home.XXXXXXXX") ;;
  ""|--update) home="$HOME"
      if [[ $EUID == 0 ]]; then echo "Run as your login user without sudo." >&2; exit 1; fi
      if [[ ${1:-} != --update ]] && launchctl print "gui/$UID/$label" >/dev/null 2>&1; then
          echo "Idle Review is already registered. Use make update to preserve your settings." >&2
          exit 1
      fi ;;
  *) echo "Usage: bash install.sh [--stage|--update]" >&2; exit 2 ;;
esac
app="$home/Applications/IdleReview.app"
state="$home/Library/Application Support/IdleReview"
agent="$home/Library/LaunchAgents/$label.plist"
if [[ ${1:-} != --stage ]]; then
    echo 'When monitoring is enabled, macOS may ask for microphone access. Setup briefly checks local audio even without Skydive. No audio is saved or sent.'
fi
if [[ ${1:-} == --update ]]; then
    update_app
    exit 0
fi
for path in "$app" "$agent" "$state"; do
    if [[ -e "$path" || -L "$path" ]]; then
        echo "Refusing to overwrite $path" >&2
        exit 1
    fi
done
if [[ ${1:-} != --stage ]]; then
    echo 'Monitoring starts enabled. With microphone access, 30 seconds of silence can interrupt Skydive work.'
    phase 'Checking the local build and macOS SDK'
    make -s all
    check_quit
fi
phase 'Verifying the app signature and preparing user folders'
codesign --verify --strict build/IdleReview.app
mkdir -p "$home/Applications" "$home/Library/LaunchAgents" "$home/Library/Application Support"
createdState=false
createdApp=false
createdAgent=false
rollback() {
    local code=$?
    trap - EXIT
    if [[ $code != 0 ]]; then
        clear_setup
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
printf '%s\n' '{"seconds":30,"keepOpen":false}' > "$state/settings.json"
phase "Copying and verifying $app"
mkdir "$app"
createdApp=true
ditto build/IdleReview.app "$app"
codesign --verify --strict "$app"
phase "Writing and validating $agent"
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
phase 'Registering Idle Review to run now and at login'
begin_setup
launchctl bootstrap "gui/$UID" "$agent"
trap - EXIT INT TERM
trap clear_setup EXIT
finish_setup
