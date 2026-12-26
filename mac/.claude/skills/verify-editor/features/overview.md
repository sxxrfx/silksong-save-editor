# Overview

How far a save is, on one screen: how complete, how long it was played, what is missing and what is nearest to done. The same facts are in Terminal.

## Sub-features

- “63% complete” in the bar, or ⌘I
- a column for each section, with how many things are missing there
- pointing at a column, or reaching it with Tab, says its number in words
- “Show them” goes to the section with the fewest things left
- changes count at once, and it says that they aren’t saved
- older versions and other slots have their own

## How to get to it (user POV)

Press “63% complete” at the top. “Back to the board” or esc closes it.

## Driving it with drive.py

`run overview`. The numbers are compared with `silksong overview 1 --json`. `overview.png` shows four tiles. In `pointed-at.png` Items is bright and the title is about Items. `not-saved-yet.png` and `an-older-version.png` have a line that says so. `everything.png` has the longest numbers there can be: 107%, 999 h and “All 864”.

## Gotchas

- The numbers and columns grow when the overview first opens in a visible window. A hidden window doesn’t move, so the pictures show the end. Names, keys and presses work from the first frame.
- The versions along the bottom stay there and can be pressed.
