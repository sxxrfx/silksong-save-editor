# Silksong is open

The game writes over the save at the next bench. So Save asks first, or waits until the game has quit.

## Sub-features

- “Save when it quits”
- “She’s at the main menu, save now”
- “Don’t save”
- “Save now” and “Don’t wait” while it waits
- the command line refuses, unless it gets `--anyway`

## How to get to it (user POV)

Press Save while Silksong runs.

## Driving it with drive.py

`run silksong-is-open`. A small program with the game’s name starts and quits. The pretend game saves twice in between, and the change has to end up on top of the last one. `silksong-is-open.png` and `waiting.png` show the question and the wait.

## Gotchas

- The game is found by the name of its program, “Hollow Knight Silksong”. That is the name in the real app (1.1.33339). The real game was never started for this check.
- Waiting ends when the editor closes, after it has asked.
