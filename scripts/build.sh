#!/bin/bash
# Builds "dist/Voice Muse.app". Set VOICEMUSE_SIGN_IDENTITY to pick a signing identity.
set -euo pipefail
cd "$(dirname "$0")/.."

source scripts/env.sh
swift build -c release
APP="dist/Voice Muse.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/VoiceMuse "$APP/Contents/MacOS/VoiceMuse"
cp scripts/Info.plist "$APP/Contents/Info.plist"
cp scripts/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# A stable identity keeps granted permissions across rebuilds; ad-hoc does not.
# The self-signed "$LOCAL" certificate is untrusted, so `find-identity -v` hides it.
# (The certificate keeps the app's earlier name: a new one would drop granted permissions.)
LOCAL="Voice Mark Local Signing"
IDENTITY="${VOICEMUSE_SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ] && security find-identity -p codesigning | grep -qF "\"$LOCAL\""; then
    IDENTITY="$LOCAL"
fi
IDENTITY="${IDENTITY:-$(security find-identity -v -p codesigning | awk -F'"' 'NF>1{print $2; exit}')}"
codesign --force --sign "${IDENTITY:--}" "$APP"
[ -n "$IDENTITY" ] && echo "signed with: $IDENTITY" || echo "signed ad-hoc: permissions must be re-granted after each rebuild"
echo "built $APP"
