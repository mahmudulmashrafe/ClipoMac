#!/bin/bash
# Builds ClipoMac and packages it as build/ClipoMac.dmg.
# Opening the .dmg shows one "Install ClipoMac" icon; double-clicking it starts
# the setup assistant (welcome → location & options → install → summary).
#   ./make-dmg.sh               -> build for this Mac's chip
#   UNIVERSAL=1 ./make-dmg.sh   -> Apple Silicon + Intel (needs full Xcode)
set -euo pipefail
cd "$(dirname "$0")"

./build.sh

VOL="ClipoMac"
APP_NAME="Install ClipoMac.app"
DMG="build/ClipoMac.dmg"
RW="build/ClipoMac-rw.dmg"
STAGE="build/dmg-stage"

echo "▸ Staging"
rm -rf "$STAGE" "$DMG" "$RW"
mkdir -p "$STAGE/.background"
cp -R build/ClipoMac.app "$STAGE/$APP_NAME"

BG="background.png"
if tiffutil -cathidpicheck Design/dmg-background.png Design/dmg-background@2x.png \
        -out "$STAGE/.background/background.tiff" >/dev/null 2>&1; then
    BG="background.tiff"            # sharp on Retina screens
else
    cp Design/dmg-background.png "$STAGE/.background/background.png"
fi

echo "▸ Creating disk image"
hdiutil create -volname "$VOL" -srcfolder "$STAGE" -ov -format UDRW -fs HFS+ "$RW" >/dev/null
ATTACH="$(hdiutil attach -readwrite -noverify -noautoopen "$RW")"
DEVICE="$(echo "$ATTACH" | grep -E '^/dev/' | head -1 | awk '{print $1}')"
MOUNT="$(echo "$ATTACH" | grep -o '/Volumes/.*' | head -1)"
DISK_NAME="$(basename "$MOUNT")"

# Custom volume icon (the black paperclip)
cp Resources/AppIcon.icns "$MOUNT/.VolumeIcon.icns"
SetFile -c icnC "$MOUNT/.VolumeIcon.icns" 2>/dev/null || true
SetFile -a C "$MOUNT" 2>/dev/null || true

if [[ "${CI:-}" == "true" ]]; then
    echo "▸ Skipping Finder window styling in CI"
else
echo "▸ Styling the Finder window (macOS may ask to let Terminal control Finder — click OK)"
osascript <<EOF || echo "  ⚠ Couldn't style the window. The .dmg still works, it just looks plain."
tell application "Finder"
    tell disk "$DISK_NAME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 120, 840, 548}
        set opts to the icon view options of container window
        set arrangement of opts to not arranged
        set icon size of opts to 128
        set text size of opts to 13
        set background picture of opts to file ".background:$BG"
        set position of item "$APP_NAME" of container window to {320, 205}
        update without registering applications
        delay 1
        close
    end tell
end tell
EOF
fi

sync
hdiutil detach "$DEVICE" -quiet || hdiutil detach "$DEVICE" -force -quiet
hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -o "$DMG" -ov >/dev/null
rm -rf "$RW" "$STAGE"

# ── Public release: sign, notarize and staple the .dmg ─────────────────────
# Needs an Apple Developer account. Set up once:
#   xcrun notarytool store-credentials clipomac-notary \
#       --apple-id you@example.com --team-id TEAMID1234 --password <app-specific-password>
# Then build with:
#   DEVELOPER_ID="Developer ID Application: Your Name (TEAMID1234)" \
#   NOTARY_PROFILE=clipomac-notary ./make-dmg.sh
if [[ -n "${DEVELOPER_ID:-}" ]]; then
    echo "▸ Signing the disk image"
    codesign --force --timestamp --sign "$DEVELOPER_ID" "$DMG"
    if [[ -n "${NOTARY_PROFILE:-}" ]]; then
        echo "▸ Sending to Apple for notarization (takes a few minutes)"
        xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
        xcrun stapler staple "$DMG"
        spctl --assess --type open --context context:primary-signature -v "$DMG" \
            && echo "  ✓ Gatekeeper accepts the .dmg"
    else
        echo "  ⚠ NOTARY_PROFILE not set: the .dmg is signed but not notarized."
    fi
fi

echo "✓ $DMG is ready."
echo "  Open it and double-click \"Install ClipoMac\" to start the setup assistant."
