# Command line

Everything that works on files works in Terminal too, without a window, for a person or an agent.

## Sub-features

- `list`, `show`, `set`, `versions`, `back`, `name`, `copy`, `export`, `open`, `check`
- `--json`
- several changes in one command: all or none, and the last word on a value counts
- an answer in words for everything that doesn’t work

## How to get to it (user POV)

`silksong help`. The program is inside the app, and `docs/TRY-IT.md` has the line for Terminal.

## Driving it with drive.py

`run command-line`. No window is started. Python reads the files after each command.

## Gotchas

- While Silksong runs, whatever writes is refused, unless it gets `--anyway`.
- Exit codes are 0 and 1, and mistakes go to standard error.
