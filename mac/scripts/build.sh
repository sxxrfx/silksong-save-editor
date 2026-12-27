#!/bin/zsh
# Builds the app, with `tests` the test program, or with `features` what drive.py needs. `all` is all three.
# `ready` builds nothing, and fails when `all` would. FRESH=yes builds everything again.
# App and tests are linked with the same three libraries, so the tests run the code that ships.
# Only what changed is compiled again. It calls the compiler itself, because `swift build` makes a larger program.
set -euo pipefail
cd "${0:A:h:h}"
what=${1:-app} bundle="build/Silksong Save Editor.app" made=build/made skill=.claude/skills/verify-editor
mkdir -p $made
# The compiler's cache only works in the folder it was made in, and this one may have been moved or copied.
[[ -f $made/cache/folder && $(<$made/cache/folder) == $PWD ]] || { rm -rf $made/cache; mkdir $made/cache; print -r -- $PWD > $made/cache/folder }
target=(-target arm64-apple-macos15.0)
flags=($target -swift-version 5 -module-cache-path $made/cache -I $made -num-threads 6 -whole-module-optimization)
compiler=$(stat -f '%N %z %m' ${$(xcrun -f swiftc):A})

# once NAME FILE… -- COMMAND…: runs the command unless it made NAME from exactly these files.
once() {
    local out=$made/$1 from; shift
    local files=("${@[1,${@[(ie)--]}-1]}") run=("${@[${@[(ie)--]}+1,-1]}")
    from=$(print -r -- "$compiler" "$run" | cat - $files | md5 -q)
    [[ -z ${FRESH:-} && -e $out && -f $out.from && $(<$out.from) == $from ]] && return
    [[ $what == ready ]] && exit 1
    print > $out.from
    $run
    print -r -- $from > $out.from
}

if [[ ! -f Resources/things || -n $(find data/things.tsv scripts/pack.py ../app/assets -type f -newer Resources/things | head -1) ]]; then
    [[ $what == ready ]] && exit 1
    python=python3
    if ! python3 -c 'import PIL' 2>/dev/null; then
        echo "Packing the pictures needs Pillow. Getting it for this folder only."
        python3 -m venv build/python && build/python/bin/pip install -q pillow
        python=build/python/bin/python3
    fi
    $python scripts/pack.py
fi

links=() known=()
for name in Core Files Editor; do
    once lib$name.a Sources/$name/*.swift $known -- swiftc -Osize $flags -parse-as-library -emit-module -emit-library -static -module-name $name \
         -emit-module-path $made/$name.swiftmodule -o $made/lib$name.a Sources/$name/*.swift
    links=($made/lib$name.a $links)
    # A change inside a function leaves this file as it was, and then nothing that uses the library is compiled again.
    known+=($made/$name.swiftmodule)
done

# parts MODULE -OPTION FILE…: only compiles, so that linking it with another library doesn't compile it again.
parts() {
    local module=$1 speed=$2 file; shift 2
    objects=($made/$module.made/${^@:t:r}.o)
    mkdir -p $made/$module.made
    { print '{'; for file in $@; print "\"$file\": {\"object\": \"$made/$module.made/${file:t:r}.o\"},"; print '"": {}}' } > $made/$module.made/map.json
    once $module.made/${1:t:r}.o $@ $known -- swiftc $speed $flags -c -module-name $module -output-file-map $made/$module.made/map.json $@
}

tests() {
    parts Tests -Onone Tests/*.swift
    once tests $objects $links -- swiftc $target $objects $links -o $made/tests
}

features() {
    once standin.dylib $skill/standin.m -- clang -O -fobjc-arc -Wno-deprecated-declarations -Wno-objc-method-access -dynamiclib -framework AppKit $skill/standin.m -o $made/standin.dylib
    once othergames.dylib $skill/othergames.c -- clang -O -dynamiclib $skill/othergames.c -o $made/othergames.dylib
    once game $skill/game.c -- clang $skill/game.c -o $made/game
    once saves Tests/{MadeUp,main}.swift Resources/things -- $made/tests make $made/saves
}

app() {
    parts silksong -Osize Sources/App/*.swift
    pack() {
        swiftc $target $objects $links -Xlinker -dead_strip -Xlinker -objc_stubs_small -Xlinker -no_exported_symbols -o $made/program
        mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
        cp $made/program "$bundle/Contents/MacOS/silksong"
        strip -rSTx "$bundle/Contents/MacOS/silksong" 2>/dev/null
        cp scripts/Info.plist "$bundle/Contents/"
        cp Resources/{things,pictures.webp,crests.webp,icon.icns} ../NOTICE.md "$bundle/Contents/Resources/"
        codesign --force --sign - "$bundle" 2>/dev/null
        ln -sfn "../Silksong Save Editor.app" $made/app
    }
    once app $objects $links scripts/{Info.plist,build.sh} Resources/{things,pictures.webp,crests.webp,icon.icns} ../NOTICE.md -- pack
}

case $what in
    app) app;;
    tests) tests;;
    features) tests; features;;
    ready) tests; features; app;;
    all) app & tests; features; wait $!;;
    *) sed -n '2,4s/^# //p' $0; exit 1;;
esac
