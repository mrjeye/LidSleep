#!/bin/bash
set -euo pipefail

cd -- "$(dirname -- "$0")"
if [[ -n ${NOTARY_PROFILE:-} && -z ${CODESIGN_IDENTITY:-} ]]; then
    printf 'NOTARY_PROFILE requires a Developer ID Application signing identity in CODESIGN_IDENTITY.\n' >&2
    exit 2
fi

if ! python3 -c 'import ds_store, mac_alias' >/dev/null 2>&1; then
    printf 'Install the packaging requirements with python3 -m pip install -r Resources/dmg-requirements.txt.\n' >&2
    exit 2
fi

./build.sh --universal
app="$PWD/build/LidSleep.app"
/usr/bin/codesign --verify --strict "$app"
version=$(/usr/bin/plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    printf 'CFBundleShortVersionString must have three numeric components, such as 1.0.0.\n' >&2
    exit 2
fi
volume_name="LidSleep $version"
name="LidSleep-$version-universal.dmg"
work=$(/usr/bin/mktemp -d "$PWD/build/package.XXXXXXXX")
mountpoint=""
mounted=false
cleanup() {
    if "$mounted"; then
        /usr/bin/hdiutil detach "$mountpoint" >/dev/null || return
    fi
    /bin/rm -rf -- "$work"
}
trap cleanup EXIT

mkdir "$work/staging"
/usr/bin/ditto "$app" "$work/staging/LidSleep.app"
/usr/bin/xcrun swift -module-cache-path "$PWD/build/ModuleCache" \
    Resources/apps-alias.swift "$work/staging/Applications"
mkdir "$work/staging/.background"
/usr/bin/xcrun swift -module-cache-path "$PWD/build/ModuleCache" \
    Resources/dmg-background.swift Resources/InstallerArtwork.jpg "$work"
/usr/bin/tiffutil -cathidpicheck "$work/Install-1x.tiff" "$work/Install-2x.tiff" \
    -out "$work/staging/.background/Install.tiff"
/bin/cp "$app/Contents/Resources/AppIcon.icns" "$work/staging/.VolumeIcon.icns"
/usr/bin/hdiutil create -srcfolder "$work/staging" -volname "$volume_name" -fs HFS+ \
    -format UDRW "$work/installer.dmg"
/usr/bin/hdiutil attach -readwrite -nobrowse -noautoopen -plist "$work/installer.dmg" > "$work/attach.plist"
mountpoint=$(python3 - "$work/attach.plist" <<'PYTHON'
import plistlib
import sys

with open(sys.argv[1], "rb") as attachment:
    entities = plistlib.load(attachment)["system-entities"]
print(next(entity["mount-point"] for entity in entities if "mount-point" in entity))
PYTHON
)
mounted=true
/usr/bin/xcrun SetFile -a C "$mountpoint"
/usr/bin/xcrun SetFile -a V "$mountpoint/.background" "$mountpoint/.VolumeIcon.icns"
python3 Resources/dmg-layout.py "$mountpoint"
/usr/bin/codesign --verify --strict "$mountpoint/LidSleep.app"
test -s "$mountpoint/.DS_Store"
/usr/bin/hdiutil detach "$mountpoint"
mounted=false
/usr/bin/hdiutil convert "$work/installer.dmg" -format UDZO -o "$work/$name"

if [[ -n ${CODESIGN_IDENTITY:-} ]]; then
    /usr/bin/codesign --sign "$CODESIGN_IDENTITY" --timestamp "$work/$name"
    /usr/bin/codesign --verify "$work/$name"
fi
if [[ -n ${NOTARY_PROFILE:-} ]]; then
    /usr/bin/xcrun notarytool submit "$work/$name" --keychain-profile "$NOTARY_PROFILE" --wait
    /usr/bin/xcrun stapler staple "$work/$name"
    /usr/bin/xcrun stapler validate "$work/$name"
fi

/usr/bin/hdiutil verify "$work/$name"
/bin/mv -f "$work/$name" "$PWD/build/$name"
printf '%s\n' "$PWD/build/$name"
