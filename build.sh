#!/bin/bash
set -euo pipefail

cd -- "$(dirname -- "$0")"
app="$PWD/build/LidSleep.app"
iconset="$PWD/build/AppIcon.iconset"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$iconset"
for size in 16 32 128 256 512; do
    /usr/bin/sips -z "$size" "$size" Resources/AppIcon.png \
        --out "$iconset/icon_${size}x${size}.png" >/dev/null
    retina_size=$((size * 2))
    /usr/bin/sips -z "$retina_size" "$retina_size" Resources/AppIcon.png \
        --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
/usr/bin/iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"
cp Info.plist "$app/Contents/Info.plist"
if [[ $# == 1 && $1 == --universal ]]; then
    architectures=(arm64 x86_64)
elif [[ $# == 0 ]]; then
    architectures=("$(uname -m)")
else
    printf 'Usage: %s [--universal]\n' "$0" >&2
    exit 2
fi

binaries=()
for arch in "${architectures[@]}"; do
    object="$PWD/build/Administrator-$arch.o"
    binary="$PWD/build/LidSleep-$arch"
    /usr/bin/xcrun clang -Wall -Wextra -Werror -arch "$arch" -mmacosx-version-min=13.0 \
        -c Sources/Administrator.c -o "$object"
    /usr/bin/xcrun swiftc -swift-version 6 -target "$arch-apple-macos13.0" -O \
        -module-cache-path "$PWD/build/ModuleCache" \
        -import-objc-header Sources/Administrator.h \
        Sources/main.swift "$object" -o "$binary"
    binaries+=("$binary")
done

executable="$app/Contents/MacOS/LidSleep"
if [[ ${#binaries[@]} == 1 ]]; then
    cp "${binaries[0]}" "$executable"
else
    /usr/bin/xcrun lipo -create "${binaries[@]}" -output "$executable"
fi

if [[ -n ${CODESIGN_IDENTITY:-} ]]; then
    /usr/bin/codesign --force --sign "$CODESIGN_IDENTITY" --options runtime --timestamp "$app"
else
    /usr/bin/codesign --force --sign - "$app"
fi
printf '%s\n' "$app"
