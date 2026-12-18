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

wait_ready() {
    local token=$1 last="" stage="" report="" seen=false
    for ((i=0; i<120; i++)); do
        if running && [[ $line == *" setup=$token "* ]]; then
            seen=true
            report=${line#* state=}
            report=${report% last=*}
            case "$line" in
                *" readiness=standby "*|*" readiness=monitoring "*)
                    [[ $line == *" keepOpen=false "* ]] || return 1
                    echo "Idle Review (PID $pid) received a local audio classification. $report."
                    return 0 ;;
                *" readiness=stopped "*)
                    echo 'Your saved Stop Monitoring setting is in effect. Audio readiness was skipped.' >&2
                    return 2 ;;
                *" readiness=denied "*)
                    echo 'Access denied. To enable it, open System Settings → Privacy & Security → Microphone → Idle Review.' >&2
                    return 1 ;;
                *" readiness=restricted "*)
                    echo 'Microphone access is restricted on this Mac. Check device management or parental controls.' >&2
                    return 1 ;;
                *" readiness=invalid "*|*" readiness=audioFailed "*)
                    echo "Setup blocked. $report. Check your saved settings or default input device." >&2
                    return 1 ;;
                *" readiness=permission1 "*) stage='Waiting for your macOS microphone decision. Choose Allow if prompted' ;;
                *" readiness=permission2 "*) stage='Retried the microphone request. Waiting for a macOS decision' ;;
                *) stage="Checking readiness • $report" ;;
            esac
            if [[ $stage != "$last" ]]; then
                /bin/bash progress.sh "$stage"
                last=$stage
            fi
        elif $seen; then
            echo 'Lost contact with the installed helper before it was ready.' >&2
            return 1
        elif ((i >= 20)); then
            echo 'Helper launch is unconfirmed. Check Login Items in System Settings.' >&2
            return 1
        fi
        sleep 1
    done
    echo "Readiness timed out. Last report: $report. Run make status to check again." >&2
    return 1
}

case "${1:-}" in
    start)
        [[ -d "$app" ]] || { echo 'Idle Review is not installed.' >&2; exit 1; }
        if ! running; then open -g "$app"; fi ;;
    wait) wait_ready "${2:?Missing setup identifier}"; exit 0 ;;
    status) ;;
    *) echo 'Usage: bash control.sh start|status|wait ID' >&2; exit 2 ;;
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
    *'Microphone permission needed'*) echo 'Run make update for automatic permission setup.' ;;
    *'Microphone access blocked'*) echo 'Check System Settings → Privacy & Security → Microphone.' ;;
esac
