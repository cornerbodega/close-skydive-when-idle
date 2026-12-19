#!/bin/bash
# Exercise the real installer against a disposable staging root, never a login job.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(mktemp -d "$PWD/build/Installer Test.XXXXXXXX")
trap 'rm -rf "$root"' EXIT
mkdir -p "$root/build" "$root/bin"
cp install.sh progress.sh control.sh landing.sh "$root/"
ditto build/IdleReview.app "$root/build/IdleReview.app"
cd "$root"
cat > bin/plutil <<'SH'
#!/bin/bash
if [[ $1 == -lint ]]; then exit 42; fi
exec /usr/bin/plutil "$@"
SH
chmod +x bin/plutil
code=0
PATH="$root/bin:$PATH" /bin/bash install.sh --stage || code=$?
[[ $code == 42 ]]
rm bin/plutil
failed=(build/Stage*)
[[ ! -e "${failed[0]}/Applications/IdleReview.app" ]]
[[ ! -e "${failed[0]}/Library/Application Support/IdleReview" ]]
[[ ! -e "${failed[0]}/Library/LaunchAgents/local.skydive.idlereview.plist" ]]
echo "PASS rollback of staged app, settings and job after injected failure"
/bin/bash install.sh --stage
settings=(build/Stage*/Library/Application\ Support/IdleReview/settings.json)
[[ $(plutil -extract keepOpen raw "${settings[0]}") == false ]]
[[ $(plutil -extract seconds raw "${settings[0]}") == 30 ]]
echo "PASS monitoring enabled and 30-second interval"

code=0
/bin/bash progress.sh --run /bin/bash -c '/bin/bash progress.sh "Testing slow step"; sleep 2.5; exit 17' > ticks || code=$?
[[ $code == 17 ]]
grep -Fq '[1s elapsed] Testing slow step' ticks
grep -Fq '[2s elapsed] Testing slow step' ticks
echo "PASS per-second progress and failure propagation"
(
    source ./landing.sh
    wide=true
    draw_sky Listening 3 30 27
    draw_sky 'Speech detected' 30 30 28
) > frames
grep -Fq 'FINAL APPROACH' frames
grep -Fq 'VOICE DETECTED' frames
if grep -Fq 'Skydive closed.' frames; then exit 1; fi
echo 'PASS landing countdown and voice reset without premature finale'

export HOME="${settings[0]%/Library/*}"
INTERVAL=47 /bin/bash control.sh save
[[ $(plutil -extract seconds raw "${settings[0]}") == 47 ]]
[[ $(plutil -extract keepOpen raw "${settings[0]}") == false ]]
if INTERVAL=0 /bin/bash control.sh save; then exit 1; fi
export PATH="$root/bin:$PATH"
cat > bin/ps <<'SH'
#!/bin/bash
[[ $3 == 123 ]] || exit 1
echo "$HOME/Applications/IdleReview.app/Contents/MacOS/IdleReview"
SH
chmod +x bin/ps
status="${settings[0]%/*}/status"
echo 'monitor=999 state=Waiting for Skydive' > "$status"
if /bin/bash control.sh status > result 2>&1; then exit 1; fi
echo 'monitor=123 setup=current readiness=denied keepOpen=false state=Microphone access blocked last=started' > "$status"
if /bin/bash control.sh wait current > result 2>&1; then exit 1; fi
grep -Fq 'Access denied' result
echo 'monitor=123 keepOpen=true state=Microphone off last=started' > "$status"
/bin/bash control.sh status > result
grep -Fq 'Start Monitoring' result
echo "PASS stale process rejected and live permission and stopped states explained"

# Exercise the registration boundary with a private home and simulated OS commands.
cat > bin/launchctl <<'SH'
#!/bin/bash
set -eu
if [[ $1 == print ]]; then
    [[ -f "$HOME/.registered" && $2 == "gui/$UID/local.skydive.idlereview" ]]
    exit
fi
[[ $1 == bootstrap && $2 == "gui/$UID" && $3 == "$HOME/Library/LaunchAgents/local.skydive.idlereview.plist" ]] || exit 1
touch "$HOME/.registered"
if [[ $FAKE_LAUNCH == ready ]]; then
    state="$HOME/Library/Application Support/IdleReview"
    echo "monitor=123 setup=$(cat "$state/setup-id") readiness=standby menu=onscreen skydive=0 seconds=30 keepOpen=false work=unknown state=Waiting for Skydive last=started" > "$state/status"
fi
SH
cat > bin/sleep <<'SH'
#!/bin/bash
if [[ -f "$HOME/next-report" ]]; then
    mv "$HOME/next-report" "$HOME/Library/Application Support/IdleReview/status"
fi
exit 0
SH
cat > bin/open <<'SH'
#!/bin/bash
if [[ $1 == "$HOME/Applications/IdleReview.app" ]]; then
    echo 'monitor=123 window=true state=Listening last=started' > "$HOME/Library/Application Support/IdleReview/status"
    exit 0
fi
[[ $1 == -g && $2 == "$HOME/Applications/IdleReview.app" ]] || exit 1
echo 'monitor=123 state=Waiting for Skydive' > "$HOME/Library/Application Support/IdleReview/status"
SH
chmod +x bin/launchctl bin/sleep bin/open
export IDLE_PROGRESS_DIR="$root/progress"
mkdir "$IDLE_PROGRESS_DIR"
printf 'all test-quit:\n\t@true\n' > Makefile
[[ $(command -v launchctl) == "$root/bin/launchctl" && $(command -v open) == "$root/bin/open" ]]
HOME="$root/Ready" FAKE_LAUNCH=ready /bin/bash install.sh > result
grep -Fq 'Installation and login registration confirmed' result
grep -Fq 'Audio check passed' result
(
    export HOME="$root/Ready"
    status="$HOME/Library/Application Support/IdleReview/status"
    report='monitor=123 setup=run readiness=monitoring menu=onscreen opened=false remaining=29 skydive=201 seconds=30 keepOpen=false state=Listening last=started'
    echo "${report/onscreen/unconfirmed window=true}" > "$status"
    echo "monitor=123 skydive=0 state=Waiting last=requestSent-201-100 observedExit-201-101" > "$HOME/next-report"
    /bin/bash control.sh wait run > result 2>&1
    grep -Fq 'visibility unconfirmed' result
    grep -Fq 'settings window open' result
    grep -Fq 'Skydive closed.' result
    /bin/bash control.sh settings > result
    grep -Fq 'settings window open' result
    echo "${report/seconds=30/seconds=60}" > "$status"
    if /bin/bash control.sh wait run > result 2>&1; then exit 1; fi
    grep -Fq 'Expected 30s' result
    for exited in 202 201; do
        echo "$report" > "$status"
        echo "monitor=123 skydive=0 state=Waiting last=requestSent-201-100 observedExit-$exited-101" > "$HOME/next-report"
        code=0
        /bin/bash control.sh wait run > result 2>&1 || code=$?
        if [[ $exited == 201 ]]; then
            [[ $code == 0 ]]
            grep -Fq 'T-29s' result
            [[ $(tail -1 result) == "  We didn't get into AI to click stop buttons." ]]
            if grep -Fq Observing result; then exit 1; fi
        else
            [[ $code == 3 ]]
            grep -Fq 'Live exit unverified' result
            if grep -Fq 'Skydive closed.' result; then exit 1; fi
        fi
    done
    echo "$report" > "$status"
    INTERVAL=30 /bin/bash control.sh interval > result
    grep -Fq 'Helper interval: 30 seconds' result
)
echo 'PASS menu warning, window fallback, interval mismatch, CLI settings and matching live exit evidence'
export HOME="$root/Timeout"
if FAKE_LAUNCH=timeout /bin/bash install.sh > result 2>&1; then exit 1; fi
grep -Fq 'launch is unconfirmed' result
[[ -d "$HOME/Applications/IdleReview.app" ]]
/bin/bash control.sh start > result
grep -Fq 'Waiting for Skydive' result
echo "PASS simulated login launch, readiness timeout and manual start"

# Substitute an inert script for the executable before exercising the update path.
export HOME="$root/Ready"
unset INTERVAL
state="$HOME/Library/Application Support/IdleReview"
helper=build/IdleReview.app/Contents/MacOS/IdleReview
cat > "$helper" <<'SH'
#!/bin/bash
[[ $1 == --stop-helper ]]
SH
chmod +x "$helper"
codesign --force --sign - build/IdleReview.app
cat > bin/open <<'SH'
#!/bin/bash
set -eu
[[ $1 == "$HOME/Applications/IdleReview.app" ]]
state="$HOME/Library/Application Support/IdleReview"
seconds=$(plutil -extract seconds raw "$state/settings.json")
echo "monitor=123 setup=$(cat "$state/setup-id") readiness=standby menu=onscreen seconds=$seconds keepOpen=false state=Waiting last=started" > "$state/status"
SH
for pair in 5:60:30 5:47:47 6:60:60; do
    version=${pair%%:*}
    rest=${pair#*:}
    plutil -replace CFBundleVersion -string "$version" "$HOME/Applications/IdleReview.app/Contents/Info.plist"
    printf '{"seconds":%d,"keepOpen":false,"extra":"preserve"}' "${rest%:*}" > "$state/settings.json"
    /bin/bash install.sh --update > result
    [[ $(plutil -extract seconds raw "$state/settings.json") == "${rest#*:}" ]]
    [[ $(plutil -extract extra raw "$state/settings.json") == preserve ]]
done
echo 'PASS isolated upgrade migrates legacy 60 once and retains custom settings'
