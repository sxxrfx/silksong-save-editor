# Close

Closing ends the program. It asks when something isn’t saved.

## Sub-features

- “Save and close”, “Close without saving”, “Keep editing”
- changes in several slots
- an agent can’t close over changes, unless it says so
- a crash loses the changes that weren’t saved, and nothing else

## How to get to it (user POV)

Close the window, or ⌘Q.

## Driving it with drive.py

`run close`. `closing.png` shows the question for two slots. After it no process and no socket is left. A copy is also killed with a change open.

## Gotchas

- `silksong quit anyway` is the way for an agent to drop changes.
