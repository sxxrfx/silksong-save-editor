# Versions

Every save is kept, along the bottom of the window. The board shows any of them, and what is different from now.

## Sub-features

- press one, drag along them, or ⌘[ and ⌘]
- press a tile that differs to bring back only that
- “Go back to this”
- a name for a version
- the copies the game itself kept

## How to get to it (user POV)

Press one at the bottom of the window.

## Driving it with drive.py

`run versions`. `looking-back.png` has blue rings around what differs, `went-back.png` the message with Undo, `name.png` the panel. Going back and Undo are checked byte for byte.

## Gotchas

- A look back never writes.
- Times come from the files. The made-up ones are spread over two weeks.
