#!/bin/zsh
set -eu
cd -- "${0:A:h}"
app="$PWD/build/Psst.app"
cache="$PWD/build/ModuleCache"
cache_stamp="$PWD/build/.module-cache-path"
if [[ -d "$cache" && "$(cat "$cache_stamp" 2>/dev/null || true)" != "$PWD" ]]; then
    rm -rf "$cache"
fi
mkdir -p "$app/Contents/MacOS" "$cache"
print -r -- "$PWD" > "$cache_stamp"
cp Info.plist "$app/Contents/Info.plist"
compiler=(xcrun swiftc)
if command -v trm >/dev/null; then
    compiler=(trm swiftc)
fi
"${compiler[@]}" -target "$(uname -m)-apple-macosx27.0" -module-cache-path "$cache" -O Sources/*.swift -o "$app/Contents/MacOS/Psst"
codesign --force --sign - "$app"
