#!/bin/zsh
set -eu
cd -- "${0:A:h}"
cache="$PWD/build/ModuleCache"
cache_stamp="$PWD/build/.module-cache-path"
if [[ -d "$cache" && "$(cat "$cache_stamp" 2>/dev/null || true)" != "$PWD" ]]; then
    rm -rf "$cache"
fi
mkdir -p "$PWD/build" "$cache"
print -r -- "$PWD" > "$cache_stamp"

sources=()
for file in Sources/*.swift; do
    [[ "$file" == "Sources/main.swift" ]] && continue
    sources+=("$file")
done
sources+=(Tests/SelfCheck.swift)

compiler=(xcrun swiftc)
if command -v trm >/dev/null; then
    compiler=(trm swiftc)
fi
"${compiler[@]}" -target "$(uname -m)-apple-macosx27.0" -module-cache-path "$cache" -O "${sources[@]}" -o "$PWD/build/PsstChecks"

if (( $# > 0 )); then
    "$PWD/build/PsstChecks" "$@"
else
    "$PWD/build/PsstChecks" --self-check
    "$PWD/build/PsstChecks" --settings-self-check
    "$PWD/build/PsstChecks" --shortcut-self-check
    "$PWD/build/PsstChecks" --benchmark-search
    "$PWD/build/PsstChecks" --clipboard-self-check
fi
