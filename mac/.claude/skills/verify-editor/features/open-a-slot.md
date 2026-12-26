# Open a slot

The first start asks which save it is and shows all four slots, how complete they are, and when they were saved. The latest one is large. After that the editor opens the last one.

## Sub-features

- choose a slot at the first start
- change slots from the menu at the top left, or with ⌘1 to ⌘4
- the same slot at the next start
- no saves on this Mac: choose a folder, or look again
- a second start for the same saves brings up the first window

## How to get to it (user POV)

Open the app. Later, press “Slot 1” at the top left.

## Driving it with drive.py

`run open-a-slot`. `which-save.png` shows slot 1 large and the others in a list, slot 4 empty. `slots.png` shows the menu. `no-saves.png` shows the two buttons. The files are compared byte for byte before and after, because looking must change nothing.

## Gotchas

- With one save only, it opens at once and nothing is asked.
- The second start is tried with `--hidden`, so that the window coming to the front is not checked.
