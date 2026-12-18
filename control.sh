#!/bin/bash
set -euo pipefail
app="$HOME/Applications/IdleReview.app"
status="$HOME/Library/Application Support/IdleReview/status"
config="${status%/*}/settings.json"

validate_interval() {
    local seconds=${INTERVAL:-}
    [[ $seconds =~ ^[1-9][0-9]*$ && ${#seconds} -le 19 && $((seconds)) -gt 0 ]] || {
        echo 'Use a positive whole number of seconds, e.g. make interval INTERVAL=30' >&2
        exit 1
    }
}

save_interval() {
    validate_interval
    local seconds=$INTERVAL
    [[ -f "$config" && ! -L "$config" ]] || exit 1
    temp=$(mktemp "$config.XXXXXXXX")
    trap 'rm -f "$temp"' EXIT
    plutil -replace seconds -integer "$seconds" -o - "$config" | plutil -convert json -o "$temp" -
    [[ $(plutil -extract seconds raw "$temp") == "$seconds" ]]
    mv "$temp" "$config"
    trap - EXIT
    echo "Saved silence interval: ${seconds}s."
}

# A saved status survives a quit. Only report it for the installed executable.
running() {
    [[ -r "$status" ]] && read -r line < "$status" || return 1
    [[ $line =~ ^monitor=([1-9][0-9]*)[[:space:]] ]] || return 1
    pid=${BASH_REMATCH[1]}
    [[ $(ps -ww -p "$pid" -o comm=) == "$app/Contents/MacOS/IdleReview" ]]
}

report_controls() {
    if [[ $line =~ [[:space:]]seconds=([1-9][0-9]*)[[:space:]] ]]; then
        echo "Helper interval: ${BASH_REMATCH[1]} seconds."
    else
        echo 'Helper interval unavailable.' >&2
        return 1
    fi
    case "$line" in
        *" menu=onscreen "*) echo 'IR menu button is onscreen according to AppKit.' ;;
        *) echo 'Warning: IR menu visibility unconfirmed. Run make settings or make interval INTERVAL=30.' >&2 ;;
    esac
    if [[ $line == *" window=true "* ]]; then echo 'Idle Review reports its settings window open.'; fi
    if [[ $line == *" opened=true "* ]]; then echo 'IR menu opened this session.'; fi
}

verify_exit() {
    running || { echo 'Start Idle Review first.'; return 1; }
    local watcher=$pid target=${1:-} event="" prior="${line##* last=}" report="" remaining=""
    local match='^requestSent-([0-9]+)-[0-9]+ observedExit-([0-9]+)-[0-9]+$'
    local limit=${2:-0} start=$SECONDS
    echo 'Observing the current or next Skydive session. This command sends no quit request. Control-C stops observation.'
    while running && [[ $pid == "$watcher" ]]; do
        if [[ $line == *" keepOpen=true "* ]]; then echo 'Monitoring stopped.'; return 1; fi
        event=${line##* last=}
        if [[ -n $target && $event != "$prior" && $event =~ $match ]]; then
            if [[ ${BASH_REMATCH[1]} == "$target" && ${BASH_REMATCH[2]} == "$target" ]]; then
                echo "Helper requested quit and observed exit for Skydive PID $target."
                return 0
            fi
            break
        fi
        if [[ $line =~ [[:space:]]skydive=([1-9][0-9]*)[[:space:]] ]]; then
            if [[ -z $target ]]; then target=${BASH_REMATCH[1]}; fi
            if [[ $target != "${BASH_REMATCH[1]}" ]]; then break; fi
        elif [[ -n $target ]]; then break
        fi
        if [[ $line == *" last=refused-"* && $line == *"Quit refused"* ]]; then break; fi
        if ((limit > 0 && SECONDS - start >= limit)); then break; fi
        report=${line#* state=}
        remaining=""
        if [[ $line =~ [[:space:]]remaining=([0-9]+)[[:space:]] ]]; then remaining=" • ${BASH_REMATCH[1]}s left"; fi
        echo "[$((SECONDS-start))s] ${report% last=*}$remaining"
        sleep 1
    done
    echo 'No matching request and observed exit. Result inconclusive.' >&2
    return 1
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
                    report_controls || return 1
                    [[ $line == *" seconds=$expected "* ]] || {
                        echo "Expected ${expected}s. Helper reported a different interval." >&2
                        return 1
                    }
                    echo "Idle Review (PID $pid) received a local audio classification. $report."
                    if [[ $line == *" readiness=monitoring "* ]]; then
                        [[ $line =~ [[:space:]]skydive=([1-9][0-9]*)[[:space:]] ]] || return 1
                        local live=${BASH_REMATCH[1]} budget=120
                        if ((expected < 100)); then budget=$((expected+20)); fi
                        /bin/bash progress.sh "Observing automatic quit for Skydive PID $live for up to ${budget}s"
                        if ! verify_exit "$live" "$budget"; then
                            echo 'Monitoring started. Live exit unverified. Use make verify to observe a full quiet interval.' >&2
                            return 3
                        fi
                    else
                        echo 'Standby only. No Skydive session available for live quit verification.'
                    fi
                    return 0 ;;
                *" readiness=stopped "*)
                    report_controls || true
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
    settings)
        running || { echo 'Idle Review is stopped. Run make start first.' >&2; exit 1; }
        open "$app"
        for ((i=0; i<6; i++)); do
            if running && [[ $line == *" window=true "* ]]; then
                echo 'Idle Review reports its settings window open.'
                exit 0
            fi
            echo "Waiting for the settings window ($i seconds elapsed)"
            sleep 1
        done
        echo 'Settings window unconfirmed. Use make status or make interval INTERVAL=30.' >&2
        exit 1 ;;
    validate) validate_interval; exit 0 ;;
    save) save_interval; exit 0 ;;
    interval)
        save_interval
        for ((i=0; i<8; i++)); do
            if running && [[ $line == *" seconds=$INTERVAL "* ]]; then
                report_controls || true
                echo "${line#* state=}"
                exit 0
            fi
            echo "Waiting for the helper to report ${INTERVAL}s ($i seconds elapsed)"
            sleep 1
        done
        echo 'Saved but active interval unconfirmed.' >&2
        exit 1 ;;
    verify) verify_exit; exit 0 ;;
    start)
        [[ -d "$app" ]] || { echo 'Idle Review is not installed.' >&2; exit 1; }
        if ! running; then open -g "$app"; fi ;;
    wait) expected=$(plutil -extract seconds raw "$config"); wait_ready "${2:?Missing setup identifier}"; exit 0 ;;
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
report_controls || true
echo "Last action: ${line##* last=}"
case "$line" in
    *keepOpen=true*) echo 'Monitoring stopped. Choose IR → Start Monitoring to resume (older versions: uncheck Keep Open).' ;;
    *'Microphone permission needed'*) echo 'Run make update for automatic permission setup.' ;;
    *'Microphone access blocked'*) echo 'Check System Settings → Privacy & Security → Microphone.' ;;
esac
