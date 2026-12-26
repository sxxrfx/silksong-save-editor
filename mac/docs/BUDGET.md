# What this app is for, and what it may cost

**Change anything in a Silksong save in seconds, and never lose a save doing it.**

What people do most:

1. Give Hornet something: a tool, a crest, rosaries, a finished journal entry.
2. Look at what is still missing.
3. Go back to how the save was before.

## Kept, changed, cut

| The browser editor | Here |
| --- | --- |
| A Python server and a web page in a browser | One small Mac app |
| Nine sections, one at a time | Everything on one board |
| A `backups` folder to copy from by hand | A strip of versions you can look at and go back to |
| "This save changed on disk", so drop one side | Your changes move on top of the game's newer save |
| Every simple value in a table | The same values, through Find |
| Play time, map pins, materium, reeled catches, tools carried | Tiles on the board |
| Kill counts, wishes, travel, bosses, crest slots, completion | The same |
| Large pictures and long texts from the game | Small pictures and one line each |
| The public website, Windows and Linux | Still the browser editor. This is a Mac app |
| `extract.py`, which reads names and pictures out of the game | Not needed here. Its output is in `data/` and in `../app/assets/` |

## Old and new

Measured on 26 December 2026 on this Mac (macOS 27.4, 16 GB) with a made-up save of 439 KB. The browser editor (old) and this app (new) took turns, 20 times each, while other programs kept the Mac busy (load 8 to 20). The table has the medians, with the lowest and the highest in brackets. Size and lines are of the app as it is now. Times and memory were measured before the overview of a save and the new look came in. The next table shows that they changed little.

| | Old | New | Better by |
| --- | --- | --- | --- |
| Installed size | 5.7 MB | 1.3 MB | 4.3 times |
| Memory while open | 283 MB (204 to 422) | 42 MB (37 to 43) | 6.7 times |
| Open another slot | 105 ms (59 to 184) | 53 ms (45 to 107) | 2 times |
| Save | 126 ms (63 to 652) | 42 ms (18 to 500) | 3 times |
| Start, with the browser's own start | 848 ms (502 to 1,851) | 323 ms (223 to 1,179) | 2.6 times |
| Start, with the browser already open | 325 ms (207 to 974) | 371 ms (198 to 1,849) | No better. It was faster in 8 of 20 turns |
| Lines of code, with tests | 2,009 | 7,877 | 3.9 times more |

**The aim was a tenth of everything, and half at the least.** Nothing reached a tenth. Size, memory, opening and saving are at half or below. Starting is only below half when the browser has to start too. The code grew: versions, going back, a command line, a socket for agents, VoiceOver and a window that draws itself are new, and 1,907 of the lines are tests.

How it was counted:

- **Size**: the old `app` folder and `serve.py`, against the new app. The browser and Python are left out, because most Macs have both already.
- **Memory**: for the old one Python, plus the page's own process and its graphics process in the smallest browser possible, a bare WebKit window that was never shown. Each section was opened once. The browser's own process (25 MB) is left out. A real browser needs more. For the new one its only process, after the same slot, a save, dialogs, settings and a look at a version.
- **Start**: from starting the program until a slot is drawn. In the first row the bare WebKit window starts too, 20 turns at load 19 to 25. The new app was faster in all of them, and in 18 of 20 turns of two earlier, noisier trials. In the second row it was open already.
- **Open** and **Save**: from the click until the slot is drawn, or until it says that it saved.
- **Lines**: every line of `Sources`, `Tests` and `scripts`, as for the old one.

## Before and after the new look

Measured on 27 December 2026 with a made-up save of 248 KB. The app without the overview and the new look, and the app with them, took turns. Of 16 pairs only the 10 count where at least half of the processor was idle before and after.

| | Before | After |
| --- | --- | --- |
| Start | 190 ms (172 to 231) | 184 ms (175 to 292) |
| Open another slot | 48 ms (44 to 52) | 45 ms (40 to 51) |
| Save | 16 ms (12 to 25) | 17 ms (13 to 35) |
| Memory while open | 28 MB (27 to 32) | 27 MB (27 to 32) |
| Open the overview | | 52 ms (47 to 55) |
| Memory with the overview open | | 39 MB (39 to 43) |
| Memory after it is closed | | 28 MB (28 to 32) |

The differences are smaller than the spread, so the new look costs nothing that can be measured here. These numbers can't be compared with the table above: the save is smaller and the Mac was quieter.

## Floors

Some costs stay however good the code is. Measured on this Mac:

- An empty window of the same size takes 191 ms and 18 MB to start at load 17, where the app took 209 ms and 36 MB. So most of the start is the time macOS needs for any window.
- The game's pictures: 602 of them at 48 by 48 take 372 KB on disk and 6 MB in memory. They and the pictures of the crests are over a third of the app.
- A save must reach the disk before it replaces the old one.
