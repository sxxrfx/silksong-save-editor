# Find

One field that finds things by name, does commands, and reaches every value in the save.

## Sub-features

- the board keeps what fits and fades the rest
- Return goes to the first one
- “rosaries 50000” or “rosaries 50k” sets a number
- “Show 1 other value”: what has no tile, by the game’s own name
- every other value, a page at a time

## How to get to it (user POV)

⌘F, or press the field at the top. The View menu has “Every Other Value”.

## Driving it with drive.py

`run find`. `cloak.png` shows four or five bright tiles, `command.png` the line that says what Return will do, `values.png` the list. The file has both the number and the value that has no tile.

## Gotchas

- A value keeps its kind: a number stays a number, and “red” is refused.
- Escape closes the list first and empties the field after that.
