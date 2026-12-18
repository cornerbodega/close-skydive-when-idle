#!/bin/bash
set -euo pipefail
app="$HOME/Applications/IdleReview.app"
status="$HOME/Library/Application Support/IdleReview/status"

# A saved status survives a quit. Only report it for the installed executable.
running() {
    [[ -r "$status" ]] && read -r line < "$status" || return 1
    [[ $line =~ ^monitor=([1-9][0-9]*)[[:space:]] ]] || return 1
    pid=${BASH_REMATCH[1]}
    [[ $(ps -ww -p "$pid" -o comm=) == "$app/Contents/MacOS/IdleReview" ]]
}

case "${1:-}" in
    start)
        [[ -d "$app" ]] || { echo 'Idle Review is not installed.' >&2; exit 1; }
        if ! running; then open -g "$app"; fi ;;
    wait|status) ;;
    *) echo 'Usage: bash control.sh start|status|wait' >&2; exit 2 ;;
esac
if [[ $1 != status ]]; then
    for ((i=0; i<20; i++)); do
        if running; then break; fi
        sleep 1
    done
fi
if ! running; then
    echo 'Cannot verify a running Idle Review. Try make start or check Login Items in System Settings.' >&2
    exit 1
fi
echo "Idle Review is running (PID $pid)."
report=${line#* state=}
echo "Latest state: ${report% last=*}"
if [[ $line =~ [[:space:]]seconds=([0-9]+)[[:space:]] ]]; then
    echo "Silence interval: ${BASH_REMATCH[1]} seconds"
fi
case "$line" in
    *keepOpen=true*) echo 'Monitoring stopped. Choose IR → Start Monitoring to resume (older versions: uncheck Keep Open).' ;;
    *'Microphone permission needed'*) echo 'Choose IR → Enable Microphone… to allow local speech detection.' ;;
    *'Microphone access blocked'*) echo 'Check System Settings → Privacy & Security → Microphone.' ;;
esac
