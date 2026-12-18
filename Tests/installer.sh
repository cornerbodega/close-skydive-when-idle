#!/bin/bash
# Exercise the real installer against a disposable staging root, never a login job.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(mktemp -d "$PWD/build/Installer Test.XXXXXXXX")
trap 'rm -rf "$root"' EXIT
mkdir -p "$root/build" "$root/bin"
cp install.sh progress.sh control.sh "$root/"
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
[[ $(plutil -extract seconds raw "${settings[0]}") == 60 ]]
echo "PASS monitoring enabled and 60-second interval"

code=0
/bin/bash progress.sh --run /bin/bash -c '/bin/bash progress.sh "Testing slow step"; sleep 2.5; exit 17' > ticks || code=$?
[[ $code == 17 ]]
grep -Fq '[1s elapsed] Testing slow step' ticks
grep -Fq '[2s elapsed] Testing slow step' ticks
echo "PASS per-second progress and failure propagation"

export HOME="${settings[0]%/Library/*}"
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
    echo "monitor=123 setup=$(cat "$state/setup-id") readiness=standby skydive=0 seconds=60 keepOpen=false work=unknown state=Waiting for Skydive last=started" > "$state/status"
fi
SH
cat > bin/sleep <<'SH'
#!/bin/bash
exit 0
SH
cat > bin/open <<'SH'
#!/bin/bash
[[ $1 == -g && $2 == "$HOME/Applications/IdleReview.app" ]] || exit 1
echo 'monitor=123 state=Waiting for Skydive' > "$HOME/Library/Application Support/IdleReview/status"
SH
chmod +x bin/launchctl bin/sleep bin/open
export IDLE_PROGRESS_DIR="$root/progress"
mkdir "$IDLE_PROGRESS_DIR"
printf 'all:\n\t@true\n' > Makefile
[[ $(command -v launchctl) == "$root/bin/launchctl" && $(command -v open) == "$root/bin/open" ]]
HOME="$root/Ready" FAKE_LAUNCH=ready /bin/bash install.sh > result
grep -Fq 'Setup complete' result
export HOME="$root/Timeout"
if FAKE_LAUNCH=timeout /bin/bash install.sh > result 2>&1; then exit 1; fi
grep -Fq 'launch is unconfirmed' result
[[ -d "$HOME/Applications/IdleReview.app" ]]
/bin/bash control.sh start > result
grep -Fq 'Waiting for Skydive' result
echo "PASS simulated login launch, readiness timeout and manual start"
