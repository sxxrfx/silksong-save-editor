# What the editor does, and how each part is proven

One file for each thing a user can do. The function with the same name in `../features.py` does it in the real app.

## Before each

`../drive.py doctor` passes, and `scripts/build.sh` has run since the last change. Each feature starts its own copy with four made-up slots: slot 1 is 63% complete with eight older copies kept by the game, slot 2 is 37%, slot 3 is 3%, and slot 4 is empty.

## Driving

`../drive.py run <name>`. By hand: `../drive.py try`, then the commands it prints.

## Proof

`steps.txt` and the pictures in `build/verified/<commit>/<name>/`. A check of a file counts for more than a check of the window. A picture has to be looked at.

## The shape of a file

A title, a paragraph on what the user gets, and four sections: `Sub-features`, `How to get to it (user POV)`, `Driving it with drive.py`, `Gotchas`. How the code does it stays out.

## Features

| | |
|---|---|
| [open-a-slot](open-a-slot.md) | choose a save, and find it again at the next start |
| [change-things](change-things.md) | give, take, set and count, one or many at once |
| [overview](overview.md) | how far a save is, and what is missing |
| [find](find.md) | by name, by command, and values that have no tile |
| [undo](undo.md) | undo, redo, drop everything |
| [save](save.md) | write the changes and keep what was there |
| [silksong-is-open](silksong-is-open.md) | save while the game runs |
| [versions](versions.md) | look back, go back, name |
| [files](files.md) | open, export and copy saves; empty and damaged slots |
| [settings](settings.md) | six settings, kept |
| [close](close.md) | close with changes, crash |
| [command-line](command-line.md) | everything on files, without a window |
| [agents](agents.md) | see and press what is in the window from outside |
| [keyboard-and-voiceover](keyboard-and-voiceover.md) | without a mouse, without seeing |
| [sizes](sizes.md) | small and large windows, light and dark |
