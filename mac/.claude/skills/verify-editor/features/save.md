# Save

Save writes the changes and nothing else. The save before is kept, and Undo puts it back.

## Sub-features

- ⌘S or the button, which counts the changes
- a message that says what was saved and that the old save is kept, with “Undo” in it
- the game saves at the same time: its save shows, with the changes on top
- a folder that can’t be written: a message, and “Try again”

## How to get to it (user POV)

Change something and press “Save 1 change”.

## Driving it with drive.py

`run save`. Python reads the file before and after and lists every value that differs: one. After Undo it is the old file, byte for byte. `saved.png` is the message in lilac. `the-game-saved.png` and `not-saved.png` are plain, because something needs a look.

## Gotchas

- When something that counts towards 100% changes, the save has a new “completionPercentage” too.
- What happens in a crash or on a full disk is in the `verify-saving` skill.
