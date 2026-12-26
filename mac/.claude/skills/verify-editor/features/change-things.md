# Change things

Everything in the save is a tile. A press gives it to Hornet or takes it, or opens a small editor when it is a number or a choice.

## Sub-features

- give and take one thing
- a number: type it, − and +, quick numbers
- a choice, such as the act
- drag over tiles to give or take all of them
- “Add 9” at a heading, and groups inside a section
- crests: give, wear, put tools in, open closed slots

## How to get to it (user POV)

Press a tile. Press the name of a section for its groups. Press a crest for its panel.

## Driving it with drive.py

`run change-things`. `number.png`, `choices.png`, `groups.png`, `crest.png` and `pick-a-tool.png` show the panels, `changed.png` the rings around all changes. At the end it saves and reads the file: the new numbers, the crest, the tool in it. Values that the editor doesn't know are the same as before.

## Gotchas

- Dragging gives when the first tile was missing, and takes when Hornet had it.
- “Add” brings things to where the game counts them as done. Numbers without an end, such as rosaries, stay as they are.
- A tool that goes into one crest doesn’t leave the others.
