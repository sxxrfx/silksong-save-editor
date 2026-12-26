# Silksong save editor for the Mac

A small Mac app that changes your *Hollow Knight: Silksong* saves, and keeps every save it replaces.

It stands beside [the editor for the browser](../README.md), and needs neither Python nor a browser.

## What it does

- **One board.** Hornet, tools, crests, items, wishes, journal, travel and bosses are all in one window. What a slot has is bright, what it lacks is dark. Click a tile to give it or take it away.
- **Overview.** Press Command-I to see how complete the save is, how long you played, and how many things are missing in each section.
- **Find.** Type a name to see where it is. Type `rosaries 50000` or `tools all` to do it. Find also reaches every simple value in the save that has no tile.
- **Earlier saves.** The strip at the bottom shows each version of the slot. Click one to see what was different, and go back to it if you want. The copies that the game keeps itself are there too.
- **Saving while the game has moved on.** If Silksong saves while you edit, your changes go on top of its newer save, and both saves are kept.

Completion changes as you edit, by the game's own rules. Sea of Sorrow items are included.

## Open it

You need macOS 15 or later on a Mac with Apple silicon, and the Command Line Tools (`xcode-select --install`). In Terminal, from this folder:

```sh
scripts/build.sh
open "build/Silksong Save Editor.app"
```

The first build packs the pictures from `app/assets` into one file. It uses Pillow for that. If your Python doesn't have it, the build downloads it into `build/python`.

[docs/TRY-IT.md](docs/TRY-IT.md) shows how to try it on a copy of your saves first.

## Command line

The same program works in Terminal, without a window:

```sh
silksong list
silksong show 1 tools rosaries
silksong overview 1
silksong set 1 rosaries=50000 tools=all "Swift Step=off"
silksong versions 1
silksong back 1
```

`silksong help` lists the rest. Add `--json` for answers that another program can read. The program is `build/Silksong Save Editor.app/Contents/MacOS/silksong`.

## Good to know

- Quit the game before you save, or go back to its main menu. The game writes its own copy of the slot at the next bench, and that copy doesn't have your changes. If Silksong is open, the editor asks first, or waits until it quits.
- Completing a wish doesn't give you its reward. Give yourself the reward as well.
- Changing the act or a boss doesn't replay or undo the scenes around it. Rooms you have already changed stay that way.
- Steam Cloud can bring back an older save. If it does, turn it off for the game while you edit.
- The editor was built from version 1.1.33339 of the game. Older saves open too.

## How it is made

- [docs/DECISIONS.md](docs/DECISIONS.md) says why it works the way it does.
- [docs/VERIFIED.md](docs/VERIFIED.md) says what was checked, how, and what wasn't.
- [docs/BUDGET.md](docs/BUDGET.md) has the sizes and times.

The code that reads and writes saves (`Sources/Core`, `Sources/Files`) doesn't know about the window (`Sources/App`).

The tests need the packed names, so build the app first:

```sh
swift build -c release --build-tests
SAVER=.build/release/saver swift test -c release --skip-build
```

## License

The code is under the [MIT license](../LICENSE). The game's art and text belong to Team Cherry, see [NOTICE.md](../NOTICE.md). This is an unofficial fan project.
