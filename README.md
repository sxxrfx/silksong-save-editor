# Silksong save editor

Edit your *Hollow Knight: Silksong* saves in a page that looks like the game's own inventory, with the game's icons.

**[Open the editor](https://sxxrfx.github.io/silksong-save-editor/)**. It runs in your browser, and your save never leaves your computer.

[![The Tools section, with every attack tool unlocked](docs/tools.jpg)](https://sxxrfx.github.io/silksong-save-editor/)

There is also [an app for the Mac](mac/README.md), which opens your slots itself and keeps every version of a save.

## What you can edit

| Section | What's in it |
| --- | --- |
| Hornet | Masks, silk, needle, abilities, rosaries, shell shards, act, Steel Soul, play time |
| Tools | Silk skills and attack, defend and explore tools, and how many you carry |
| Crests | Every crest, its locked slots and the tools in them, and the Vesticrest |
| Items | Keys, supplies, quest items, mementos, relics, materium and reeled catches |
| Wishes | Not found, accepted or completed |
| Journal | Kill counts for all 265 entries |
| Travel | Maps, Bellways, Ventrica stations, bellshrines, lost fleas and map pins |
| Story | Bosses and melodies. Clear a boss to fight it again |
| All fields | Every other simple value in the save, by name |

Completion updates as you edit, worked out the same way the game does it. Sea of Sorrow items are included.

| | |
| --- | --- |
| ![The Crests section, with the tools equipped in the Reaper crest](docs/crests.jpg) | ![The Travel section, with a picture of each area](docs/travel.jpg) |

## Use it on the website

[![Video: open a save, unlock tools, change crest and download the result](docs/web.gif)](docs/web.mp4)

1. Quit the game, and make a copy of your save somewhere safe.
2. Open [the editor](https://sxxrfx.github.io/silksong-save-editor/) and choose your save file, `user1.dat` to `user4.dat`.
3. Make your changes and select **Download**.
4. Put the downloaded file back in your save folder, with the same name.

Your save folder is one of these. Inside it, open `default`, or the folder named after your Steam ID.

| System | Folder |
| --- | --- |
| Windows | `%USERPROFILE%\AppData\LocalLow\Team Cherry\Hollow Knight Silksong\` |
| macOS | `~/Library/Application Support/unity.Team-Cherry.Silksong/` |
| Linux | `~/.config/unity3d/Team Cherry/Hollow Knight Silksong/` |

If Steam Cloud brings back the old save, turn it off for the game while you swap the files.

## Edit your slots directly

Browsers don't let a website open the game's save folder. Run the editor on your own computer and it lists your slots and saves straight to them. You need Python 3.8 or newer.

```sh
git clone https://github.com/sxxrfx/silksong-save-editor
cd silksong-save-editor
python3 serve.py
```

On Windows, use `python serve.py`.

[![Video: pick a slot, edit it, review the changes and save](docs/local.gif)](docs/local.mp4)

Each save is copied to the `backups` folder before it is overwritten. If the game has changed a save since you opened it, the editor won't overwrite it.

## Keyboard

| Key | Does |
| --- | --- |
| Arrow keys | Move between items |
| Space or Enter | Turn the item on or off |
| `/` | Search everything |
| Ctrl or ⌘ Z | Undo |
| Ctrl or ⌘ S | Save or download |

## Good to know

- Completing a wish doesn't give you its reward. Unlock the reward as well.
- Changing the act or a boss doesn't replay or undo the scenes around it. Rooms you have already changed stay that way.
- The editor was built from version 1.1.33339 of the game. Older saves open too.

## Work on it

There is nothing to install or build. The site is the `app` folder, in plain JavaScript.

```sh
node --test test/*.test.js
```

`./check` proves everything in this repository, the Mac app included, and runs a part again only when something it reads has changed.

After a game update, rebuild the icons and item list from an installed copy. This reads the macOS version of the game and changes nothing in it.

```sh
pip install UnityPy TypeTreeGeneratorAPI Pillow pycryptodome dnfile
python3 extract.py "/Applications/Hollow Knight Silksong.app"
```

## License

The code is under the [MIT license](LICENSE). The game's art and text are not: they belong to Team Cherry. The fonts are under the SIL Open Font License. See [NOTICE.md](NOTICE.md).

This is an unofficial fan project, not made or endorsed by Team Cherry.
