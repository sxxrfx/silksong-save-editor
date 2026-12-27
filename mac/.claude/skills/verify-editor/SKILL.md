---
name: verify-editor
description: "Drive the real Silksong save editor (a Mac window and its command line) and prove what a user can do with it: hidden copies with made-up saves, clicks, keys, VoiceOver, pictures, and the save files read by other code. Use before saying that a change to the editor works, after any change under Sources/ or Resources/, and to run or extend the feature map in features/."
---

# Verify the Silksong save editor

The editor is one program: a window with everything in a save on it, and a command line that does the same and can also press things in the window. `drive.py` runs hidden copies of the release build. Each has its own home folder with made-up saves, so nothing here comes near the user's saves, screen, pointer or clipboard.

Run everything from the `mac` folder. `D=.claude/skills/verify-editor/drive.py`.

## Launch

```
scripts/build.sh all    # makes build/Silksong Save Editor.app, the made-up saves and the stand-ins
$D try                  # one copy to look around in; prints how to talk to it, ends when you press Return
```

A copy is ready when `silksong state` answers. `drive.py` waits for that. By hand it is:

```
A="build/Silksong Save Editor.app/Contents/MacOS/silksong"
build/made/tests make /some/empty/folder/saves
"$A" --hidden --saves /some/empty/folder/saves --data /some/empty/folder/data &
"$A" --data /some/empty/folder/data state
```

Never start the app without `--saves` and `--data`, or a HOME of its own. Without them it opens the user's real saves. Without `--hidden` it comes to the front.

## Doctor

```
$D doctor
```

It changes nothing in the repo. It checks that the build is signed, starts and answers, and that the tools it needs are there. `run` does this first and stops if it fails. `--app PATH` drives another build. `../check features` builds what has changed and then runs all of them.

## Drive

```
$D list                       # every feature, one line each
$D run                        # all of them, about 20 seconds
$D run find settings          # some
```

Three copies work at the same time. Each sees only the pretend Silksong that was started in its own home folder, so neither another copy nor the user's own game disturbs it.

Each feature is a function in `features.py`, described in `features/<name>.md`. In it:

- `c.click('Save 1 change')` finds the control or tile by its name, and presses the mouse at that point of the window. The window works out itself what is there. `to=` drags to another one.
- `c.keys('cmd+z', 'return')` sends keys through the window's own handling. `c('type', 'cloak')` types where the keyboard is.
- `c('press', 'Clawline')` runs the command line, which is a surface of its own. It is also how menu items are chosen.
- `c.state()`, `c.value('Masks')`, `c.controls()`, `c.message()` say what the window shows.
- `c.player(1)`, `c.slot(1)`, `c.kept(1)` read the files with Python code that shares nothing with the editor.
- `c.game_saves(1, geo=777)` writes a save the way the game does. `c.plays()` starts a program with the game's name.
- `c.voiceover()` is what VoiceOver would find, with what is under the middle of each.
- `c.until(test)` waits for a result. Never sleep for one. Where the editor itself waits for seconds, `Copy(hurry=True)` makes its waits ten times shorter.

`standin.m` is loaded into each copy and takes the place of the clipboard, Finder and the panel for choosing files. It also drops a file on the window. What the editor asked of them is in `c.asked()`. Everything else is the shipped code.

## Evidence

`build/verified/<feature>/` holds `steps.txt` (the commit, each command, each check, what was seen) and the pictures. The next run replaces them. `build/verified/result.json` has a line for each feature. `--out` puts them elsewhere.

A feature is proven when its checks pass on the release build, the file on the disk has what the window says, and the pictures show what the feature's file says they show. Look at the pictures: a check can't see that a number is covered by the one beside it. That happened, and only a picture showed it.

`../check tests` proves nothing about the window. Neither does this prove that a save survives a crash or a full disk. For that there is `verify-saving`.

## Not driven here

Say so when you report, and check them by hand if the change is about them:

- the window on the screen: moving it by its bar, full screen, the three round buttons, the pointer over a tile
- the real panel for choosing a file, the real Finder, a file dragged by a real pointer
- cua-driver reading the window from outside. It starts, answers and stops here, but it can't see a hidden window.
- Silksong itself. The program with its name is a stand-in.

## Cleanup

`drive.py` ends the copies it started, by their process number, and removes their folders, also after a failure or Control-C. The evidence stays. Never end copies by name: the user's own editor has the same one.

## Helpers

- `drive.py`: the above. Without words it prints its help.
- `features.py`: what is done and checked.
- `standin.m`: see Drive. `othergames.c` hides every other Silksong from a copy, and `game.c` is the pretend one. `build.sh` compiles them.

## Extending it

A new thing a user can do needs a function in `features.py` and a file in `features/`, in the shape that `features/README.md` gives. See the check fail once, on a build without the change (`--app`), before you trust it.
