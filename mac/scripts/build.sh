#!/bin/zsh
# Calls the compiler itself, because `swift build` makes a larger program.
set -euo pipefail
cd "${0:A:h:h}"
app="build/Silksong Save Editor.app" made=build/made
flags=(-Osize -swift-version 5 -target arm64-apple-macos15.0 -whole-module-optimization)
# The same place `swift build` uses, so that the 200 MB aren't on the disk twice.
cache=$(ls -d .build/out/ModuleCache.noindex 2>/dev/null || echo $made/cache)
flags+=(-module-cache-path $cache)
mkdir -p $made
if [[ ! -f Resources/things || data/things.tsv -nt Resources/things || scripts/pack.py -nt Resources/things ]]; then
    python=python3
    if ! python3 -c 'import PIL' 2>/dev/null; then
        echo "Packing the pictures needs Pillow. Getting it for this folder only."
        python3 -m venv build/python && build/python/bin/pip install -q pillow
        python=build/python/bin/python3
    fi
    $python scripts/pack.py
fi
links=()
for name in Core Files Editor; do
    swiftc $flags -parse-as-library -emit-module -emit-library -static -module-name $name -I $made \
           -emit-module-path $made/$name.swiftmodule -o $made/lib$name.a Sources/$name/*.swift
    links=(-l$name $links)
done
swiftc $flags -module-name silksong -I $made -L $made $links -Xlinker -dead_strip -Xlinker -objc_stubs_small -Xlinker -no_exported_symbols \
       Sources/App/*.swift -o $made/silksong
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp $made/silksong "$app/Contents/MacOS/silksong"
strip -rSTx "$app/Contents/MacOS/silksong" 2>/dev/null
cp scripts/Info.plist "$app/Contents/"
cp Resources/{things,pictures.webp,crests.webp,icon.icns} ../NOTICE.md "$app/Contents/Resources/"
codesign --force --sign - "$app" 2>/dev/null
du -sh "$app"
