# What was checked

The app of commit `d1db8fd` was checked on 27 December 2026, on one Mac (macOS 27.4, 16 GB). The checks of saving ran on 26 December. The code that writes saves has not changed since.

All saves in these checks were made up. A copy of a real save was also read, written back and compared, and it stayed out of the repo.

## Is a save ever lost?

Three promises:

1. Whatever moment it stops, the slot holds one whole save, old or new, never a mix.
2. When the editor says "saved", the save that was there before is kept as a version.
3. A save that the game makes in the meantime is never silently lost. It stays in the slot, or goes back there, or is kept as a version.

| Check | Result |
| --- | --- |
| A model of saving in TLA+, in every order: three editors, the game, a crash, a disk that fills up | No promise broken. Two saves by the game and a crash: 19,100,314 states. One save by the game and two crashes: 2,617,212 states |
| The model with one guard taken out, eleven times | All eleven caught |
| The real code, killed with `kill -9` at each step, while the game saves at each step in different ways | All promises held, also after the next start and the next save |
| The real code with the game's steps between its own, at three speeds | All promises held. The code's steps came in the order that the model allows |
| Four windows and the game as five processes, 100 saves against 60 | 80 of 80 runs passed. Before the last fix about 1 run in 20 lost a save of the game |
| A small disk with 0 to 360 KB free, while the game saves too | 656 saves, 451 refused, all promises held |
| The real code with one guard taken out, twelve times | All twelve caught. One, where two threads share a file, first got past the tests on a busy Mac. That test has threads of its own now, and caught it in 6 of 6 runs |

`.claude/skills/verify-saving/SKILL.md` says how to run these again and what they take for granted.

## Is a save the same after writing?

- Saves of every made-up shape come back byte for byte when nothing was changed, wrapped for the Mac and as plain JSON.
- A change alters the values it should, and no other byte of the rest. Code that shares nothing with the editor read the files and compared them.
- Numbers keep the text they had, such as `1.0` and `1.401298E-45`.
- A file that was cut short, has a wrong byte in it, isn't JSON, or belongs to the first Hollow Knight is refused with the reason. Its bytes stay as they were.
- The names of values were compared with the ones in the installed game, version 1.1.33339. The game's file was only read.

These are part of the 91 unit tests. All of them passed again on this code.

## The features

Each feature was used in the finished app, in a hidden window: clicks, keys, the command line, and the files read afterwards. All 281 checks passed, and all 63 pictures were looked at.

| Feature | Checks | What was shown |
| --- | --- | --- |
| Open a slot | 17 | Four slots, an empty one, a folder without saves, the same slot at the next start |
| Change things | 30 | Give, take, sweep, count, crests, all of a kind |
| Overview | 22 | The numbers are the ones of the command line, each section can be pointed at, changes count before they are saved, the longest numbers fit |
| Find | 17 | By name, by command, values without a tile, and a number that is refused is told in words |
| Undo | 6 | One step, many steps, all changes |
| Save | 16 | The change is in the file, the save before it is kept, the game saved in between, a locked folder |
| Silksong is open | 10 | It asks, waits for the game to quit, or saves at once. The game was a pretend one |
| Versions | 19 | Look back, bring back one thing, go back, undo that, name |
| Files | 21 | Open, export, copy, an empty slot, a damaged slot |
| Settings | 11 | All six work and are kept |
| Close | 12 | It asks about changes, no process is left, it starts again after a crash |
| Command line | 16 | Every command that works on files, and its errors |
| Agents | 10 | See and press what is in the window. Only the same user can, and no network port is open |
| Keyboard and VoiceOver | 29 | Everything can be reached without a mouse and has a name |
| Window sizes | 45 | Smallest to large, light and dark, no text cut off |

The pictures and the steps are in `build/verified/d1db8fd`, which isn't in git. `.claude/skills/verify-editor/drive.py run` makes them again.

Another program also read the window from outside, the way VoiceOver does. It found 915 elements and could press them.

## Faults found on the way

Two reviewers looked for faults and found 17, among them a crash and a wrong message that the game had saved. Later checks found three more: a save of the game that could be lost when both saved at the same moment, tiles that VoiceOver couldn't find, and a version that was shown although its file held something else. All 20 are fixed. The 17 and the lost save each have a test that failed before the fix.

## Old and new

The browser editor (old) and this app (new) took turns on the same Mac with the same made-up save. These are medians. Times and memory were measured before the overview and the new look came in, which changed them by less than the spread. [BUDGET.md](BUDGET.md) has the ranges and says how each one was counted.

| | Old | New |
| --- | --- | --- |
| Installed size | 5.7 MB | 1.3 MB |
| Memory while open | 283 MB | 42 MB |
| Open another slot | 105 ms | 53 ms |
| Save | 126 ms | 42 ms |
| Start, with the browser's own start | 848 ms | 323 ms |
| Start, with the browser already open | 325 ms | 371 ms |
| Lines of code, with tests | 2,009 | 7,877 |

The aim was a tenth of everything, and nothing reached it. Other programs kept the Mac busy during all runs, so the times would be lower on a quiet one.

## Not tested

- **The real game.** It was never started. Nobody has loaded a save from this app in Silksong yet, and nobody has watched how the game writes its file. The checks let it write in three ways.
- **A power cut.** The app writes in an order that should survive one.
- **Steam Cloud**, which can bring back an older save.
- **A disk that can't swap two files**, such as a memory card. The app should refuse to save there.
- **VoiceOver with a person listening.**
- **A real mouse on the title bar, a file dragged from Finder, the Open window of macOS, and full screen.** The window was hidden in every check, so a normal start that comes to the front wasn't watched either.
- **Other Macs** and other versions of macOS. The app is built for Apple silicon and macOS 15 or later. It cannot run on an Intel Mac.
