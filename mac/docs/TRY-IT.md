# Try it

Everything here is in Terminal, from the `mac` folder. Build both programs first:

```sh
scripts/build.sh
swift build -c release --product saver
```

The first line makes the app. The second makes the program behind the made-up saves. Nothing is installed.

## With made-up saves

```sh
app="build/Silksong Save Editor.app/Contents/MacOS/silksong"
.build/release/saver make build/try/saves Resources/things
"$app" --saves "$PWD/build/try/saves" --data "$PWD/build/try/data"
```

This makes four made-up slots, one of them empty, and opens them. Nothing you do there reaches your real saves.

## With a copy of your saves

```sh
mkdir -p build/mine
cp -Rp ~/Library/"Application Support"/unity.Team-Cherry.Silksong/default build/mine/
"$app" --saves "$PWD/build/mine/default" --data "$PWD/build/mine/data"
```

Choose a slot first. Things to try:

1. Click a dark tile. Press Save.
2. Type `rosaries 50000` in Find and press Return.
3. Click an earlier save in the strip at the bottom. What was different then has a ring. Go back to it.
4. Press Command-I to see what is still missing.
5. Press Command-Z until everything is as it was.

## With your real saves

Quit Silksong first.

```sh
open "build/Silksong Save Editor.app"
```

It opens the save folder of the game. It writes nothing until you press Save, and then it keeps the save that was there. Kept saves are in `~/Library/Application Support/Silksong Save Editor`.

Nobody has loaded a save from this editor in the game yet. After your first real save, start Silksong and look at the slot. If anything is wrong, quit the game, open the editor and go back to the version before.

## In Terminal, by name

```sh
alias silksong="'$PWD/build/Silksong Save Editor.app/Contents/MacOS/silksong'"
silksong help
```
