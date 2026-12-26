# Files

Saves from elsewhere, in the Mac form, the Switch form or as plain JSON. Copies between slots. Slots that are empty or damaged.

## Sub-features

- “Open a File…”, or drop one on the window
- export
- “Copy to Another Slot…”
- an empty slot: bring back its last version, copy one here, open a file
- a damaged slot: the reason, and the last good version
- “Show in Finder”

## How to get to it (user POV)

The File menu. The page for an empty or damaged slot comes by itself.

## Driving it with drive.py

`run files`. `opened.png`, `copy.png`, `empty.png` and `damaged.png` show the four pages. The damaged file is compared byte for byte: it is refused, not touched, and kept as a version.

## Gotchas

- A slot counts as empty when its file has been gone for ten seconds, because the game takes the old one away before it puts the new one there.
- A file that can’t be read never goes into a slot.
