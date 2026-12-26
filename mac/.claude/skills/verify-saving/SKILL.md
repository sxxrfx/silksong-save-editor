---
name: verify-saving
description: "Check that the Silksong save editor never loses or breaks a save: a model of saving checked in every order (TLA+), the real code killed at every step, races with a pretend game and other windows, and a full disk. Use before and after any change to Sources/Files/Slot.swift, Versions.swift or Disk.swift, or to how Sources/Editor/Session.swift calls them."
---

# Verify saving

**The promises.**

1. Whatever moment it stops, the slot holds one whole save, old or new, never a mix.
2. When the editor says "saved", the save that was there before is kept as a version.
3. A save that the game makes in the meantime is never silently lost: it stays in the slot or goes back there, or it is kept as a version.

**The harm.** Hours of play are gone, and nothing tells the user.

Three checks, because each sees what the others can't:

| Check | What it runs | What it can't see |
|---|---|---|
| `check` with `Saving.tla` | A model of the design in every order: three editors, two saves by the game, a crash, and a disk that fills up and empties at any time | Whether the code does the same |
| `FilesTests` | The real code: the game's steps at each step of a save, `kill -9` at each step, a second window at each step, and five processes at once | Orders that nobody wrote down |
| `full-disk` | The real code on a small disk in memory with 0 to 360 KB free, while the game saves too | |

`mutants` checks the last two. It takes one guard at a time out of the code, as `Broken` does in the model, and the tests must fail.

## Does your change touch it?

| Files | Read next to |
|---|---|
| `Sources/Files/Slot.swift`, all of it | Every action in `Saving.tla`. The name in brackets is the function |
| `Sources/Files/Versions.swift`: `keep`, `has`, `markNotUsed` | `Keep`, `KeepMine`, `KeepOut`, `Drop` |
| `Sources/Files/Disk.swift`: `writeFile`, `replaceFile` | `Write` |
| `Sources/Editor/Session.swift`: `open`, `read`, `put`, `fileChanged` | `Open`, `base`, `Rest` |

Confirmed to describe the code at commit: `b4a9cb4`

`git diff THAT_COMMIT -- Sources/Files Sources/Editor/Session.swift` shows what has changed since. Read it before you trust a pass.

## Run

From the `mac` folder:

```
swift build -c release --build-tests
SAVER=.build/release/saver swift test -c release --skip-build --filter FilesTests    # 15 s
.claude/skills/verify-saving/full-disk                                               # 20 s
CRASHES=1 .claude/skills/verify-saving/check                                         # the model and its eleven broken copies, about 15 minutes
.claude/skills/verify-saving/mutants                                                 # the last commit with each guard taken out, about 20 minutes
```

`check none` runs only the model, `check "no lock"` one broken copy, `mutants no-lock` one broken version of the code. `GAME_SAVES=1` makes the model small enough for a minute. `check` needs Java 11 or later and TLC 2.19, which is `tla2tools.jar` 1.7.4 from the TLA+ project's releases on GitHub, in `~/.cache/tla/` or at `$TLA_JAR`.

It passes when `check` says `holds` and then `caught` for each broken copy, the tests pass, `full-disk` ends with "Every promise held.", and each line of `mutants` begins with `ok`. `NO ANSWER` means a run was too slow or crashed, which proves nothing. `WRONG` for a broken version means that the tests have gone blind.

## Read a failure

`check` names the folder with TLC's output (`OUT=folder` chooses it). Read it with `/statechart`, which tells the shortest way to the failure in plain words. Then find each step in the code:

- The code can do these steps in this order: a real bug. Write the same case as a test in `SlotTests.swift`, see it fail, fix the code, see it pass.
- The code can't: a mistake in the model. Change that step, and say in the comment which call it is.
- Never make a promise weaker, forbid the game to do something, or lower a bound to get a pass.

A failing test names the promise: `AlwaysWhole`, `BeforeIsKept`, `GameIsKept`, `GameIsSeen` and `NothingDropped` are the invariants at the end of `Saving.tla`, and `World.problems` checks the same ones on real files. "killed at 5, game at 2" is the step of `Slot.put` where the process died, and the one where the game began to save.

When you change the design, change the code and the model together, add the mistake that your change prevents to `check` and to `mutants`, and see both fail. Then put the new commit here.

## What a pass means

The bounds are in the table above. What they leave out, or take for granted:

- **How the game saves.** Nobody here has watched Silksong write. The model lets it save in three ways: a new file renamed over the old one, the old file moved away first, or the old file emptied and written again. In the third way it opens the file, empties it and writes it, in three steps. macOS doesn’t do the first two at once even when the game asks for that: in a test, 139 of 1,964 files were emptied after they had left the slot and been read.
- **A file that the game has open for more than a second before it empties it.** `Slot.rest` gives it that second when Silksong is open, before anybody decides what came out. When Silksong is closed there is no wait.
- **A broken save that nobody has touched for ten seconds** counts as given up. If the game then goes on writing it, that save can be lost.
- **The same save again.** Putting in what is there already writes nothing, so the model has no step for it. `theSameSaveAgain` tests it.
- **Two saves with the same 64-bit fingerprint.** A slot that is empty or broken in the same way as when the user looked counts as seen, even if the game was there in between.
- **A power cut.** Files go to the disk in order (`F_BARRIERFSYNC`). The check trusts that, and that macOS swaps two names in one step (`renamex_np`).
- **A disk that can't swap two files**, such as a memory card. The editor refuses to save there and says why. No test does it.
- **Steam Cloud**, which can bring back an older save whenever it likes.
- **What the user deletes.** The settings can let old versions go. `VersionsTests.swift` checks which ones stay.
