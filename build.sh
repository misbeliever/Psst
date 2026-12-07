#!/bin/zsh
set -eu
cd -- "${0:A:h}"
app="$PWD/build/Psst.app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/Info.plist"
compiler=(xcrun swiftc)
if command -v trm >/dev/null; then
    compiler=(trm swiftc)
fi
"${compiler[@]}" -target "$(uname -m)-apple-macosx27.0" -module-cache-path "$PWD/build/ModuleCache" -O Sources/*.swift -o "$app/Contents/MacOS/Psst"
codesign --force --sign - "$app"
