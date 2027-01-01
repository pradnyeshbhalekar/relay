#!/bin/bash
# Signs the built Relay, backs up the installed one, and replaces it.
# macOS ties permissions such as the microphone to the signature, so without a fixed one it asks again after every build.
set -euo pipefail
cd "$(dirname "$0")/.."
new=build/Build/Products/Release/Relay.app
app=/Applications/Relay.app
binary="^$app/Contents/MacOS/Relay"

identity=$(security find-identity -p codesigning | awk '/"Relay Local Signing"/ { print $2; exit }')
if [ -n "$identity" ]; then
    codesign --force --sign "$identity" --identifier local.relay.Relay "$new"
else
    echo 'No "Relay Local Signing" certificate, so macOS will ask for permissions again.'
fi
codesign --verify --deep --strict "$new"

if [ -d "$app" ]; then
    mkdir -p build/backup
    version=$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")
    ditto -c -k --keepParent "$app" "build/backup/Relay-v$version-$(date +%Y%m%d-%H%M%S).zip"
fi
osascript -e 'quit app id "local.relay.Relay"' || true
for _ in 1 2 3 4 5 6 7 8; do pgrep -f "$binary" > /dev/null || break; sleep 1; done
if pgrep -f "$binary" > /dev/null; then echo "Relay didn't quit."; exit 1; fi

ditto "$new" /Applications/Relay-new.app
rm -rf "$app"
mv /Applications/Relay-new.app "$app"
open "$app"
