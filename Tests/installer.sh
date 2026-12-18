#!/bin/bash
# Exercise the real installer against a disposable staging root, never a login job.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(mktemp -d "$PWD/build/Installer Test.XXXXXXXX")
trap 'rm -rf "$root"' EXIT
mkdir -p "$root/build" "$root/bin"
cp install.sh "$root/"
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
failed=(build/Stage*)
[[ ! -e "${failed[0]}/Applications/IdleReview.app" ]]
[[ ! -e "${failed[0]}/Library/Application Support/IdleReview" ]]
[[ ! -e "${failed[0]}/Library/LaunchAgents/local.skydive.idlereview.plist" ]]
echo "PASS rollback of staged app, settings and job after injected failure"
/bin/bash install.sh --stage
settings=(build/Stage*/Library/Application\ Support/IdleReview/settings.json)
[[ $(plutil -extract keepOpen raw "${settings[0]}") == true ]]
[[ $(plutil -extract seconds raw "${settings[0]}") == 60 ]]
echo "PASS default Keep Open and 60-second interval"
