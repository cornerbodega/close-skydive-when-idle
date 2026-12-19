#!/bin/bash
# One clock covers the installer and its nested build, including cold Swift builds.
set -euo pipefail
if [[ $1 != --run ]]; then
    if [[ -n ${IDLE_PROGRESS_DIR:-} ]]; then
        echo "$1" > "$IDLE_PROGRESS_DIR/next"
        mv "$IDLE_PROGRESS_DIR/next" "$IDLE_PROGRESS_DIR/phase"
    fi
    echo "• $1"
    exit 0
fi
shift
mkdir -p build
IDLE_PROGRESS_DIR=$(mktemp -d "$PWD/build/Progress.XXXXXXXX")
export IDLE_PROGRESS_DIR
trap 'rm -rf "$IDLE_PROGRESS_DIR"' EXIT
/bin/bash progress.sh 'Starting setup'
(
    while sleep 1 && [[ -f "$IDLE_PROGRESS_DIR/phase" && ! -e "$IDLE_PROGRESS_DIR/live" ]] && kill -0 "$$" 2>/dev/null; do
        IFS= read -r phase < "$IDLE_PROGRESS_DIR/phase" || break
        printf '[%ds elapsed] %s…\n' "$SECONDS" "$phase"
    done
) &
ticker=$!
result=0
"$@" || result=$?
kill "$ticker" 2>/dev/null || true
wait "$ticker" 2>/dev/null || true
exit "$result"
