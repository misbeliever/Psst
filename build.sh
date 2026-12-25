#!/bin/zsh
set -euo pipefail
cd -- "${0:A:h}"
app="$PWD/build/Psst.app"
cache="$PWD/build/ModuleCache"
cache_stamp="$PWD/build/.module-cache-path"
if [[ -d "$cache" && "$(cat "$cache_stamp" 2>/dev/null || true)" != "$PWD" ]]; then
    rm -rf "$cache"
fi
icon_src="$PWD/Resources/MidnightPeek.png"
icon_cache="$PWD/build/Psst.icns"
mkdir -p "$PWD/build" "$cache"
if [[ -f "$icon_src" && ( ! -f "$icon_cache" || "$icon_src" -nt "$icon_cache" ) ]]; then
    iconset="$PWD/build/Psst.iconset"
    rm -rf "$iconset"
    mkdir -p "$iconset"
    for spec in 16:16x16 32:16x16@2x 32:32x32 64:32x32@2x 128:128x128 256:128x128@2x 256:256x256 512:256x256@2x 512:512x512 1024:512x512@2x; do
        size="${spec%%:*}"
        name="${spec#*:}"
        sips -z "$size" "$size" "$icon_src" --out "$iconset/icon_${name}.png" >/dev/null
    done
    iconutil -c icns "$iconset" -o "$icon_cache"
    rm -rf "$iconset"
fi
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
print -r -- "$PWD" > "$cache_stamp"
cp Info.plist "$app/Contents/Info.plist"
if [[ -n "${HOMEBREW_FORMULA_PREFIX:-}" ]]; then
    # Keep cask quit events separate while preserving the original preferences domain.
    id=$(plutil -extract CFBundleIdentifier raw Info.plist)
    plutil -insert PsstDefaultsSuite -string "$id" "$app/Contents/Info.plist"
    plutil -replace CFBundleIdentifier -string "$id.formula" "$app/Contents/Info.plist"
fi
cp LICENSE NOTICE "$app/Contents/Resources/"
if [[ -f "$icon_cache" ]]; then
    cp "$icon_cache" "$app/Contents/Resources/Psst.icns"
fi
compiler=(${=PSST_SWIFTC:-xcrun swiftc})
"${compiler[@]}" -target "$(uname -m)-apple-macosx27.0" -module-cache-path "$cache" -O Sources/*.swift -o "$app/Contents/MacOS/Psst"
codesign --force --options runtime --sign - "$app"
