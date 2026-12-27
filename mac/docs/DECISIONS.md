# Decisions

**One small Mac app, in Swift with AppKit.** A website cannot open the slots itself, so the browser editor needs Python for that. AppKit is already on every Mac, so the app only carries its own code, the game's names and one sheet of pictures. The same program is the command line.

**`Core` knows nothing about the Mac.** It reads a save, knows the rules and keeps the changes, using only Swift's own library. AES is handed to it. So the same code can be compiled for a web page later. That hasn't been tried, because this Mac has no Swift for the web installed.

**Numbers keep their text.** Silksong writes `1.0` and `5` for different kinds of values, and long decimals. The editor only takes `playerData` apart, keeps every value as the text it was, and copies the rest of the file as it is. A save without changes comes back byte for byte.

**Changes are a list of steps on top of a save.** What is on screen is the save with the steps done on it. Undo leaves out the last step. When the game saves, the same steps are done on its new save.

**A save goes in by swapping two whole files.** macOS swaps two names in one step, so the slot always has a whole file in it. What comes out is looked at before it goes away. If it isn't the save the user was looking at, somebody saved in the meantime, and that goes back. The name of the editor's own file says what goes in and what should come out, so the next start can finish after a crash. A first design compared the times of the files. The model in `.claude/skills/verify-saving` showed how that could put an old save over a newer one, so it went.

**While Silksong is open, a save that came out rests for a second.** A test that saved from five processes at once lost one of the game's saves about once in twenty runs. macOS lets a program open a file, and empties that file a moment later, even if it has left the slot by then. The model had taken that for one step. Now it takes three, and nothing is decided about a file before it has rested. The model showed that a rest just before the file goes away isn't enough: a crash could then leave the slot behind the game. When Silksong is closed nobody else writes there, so saving takes no longer.

**One file for each version, with its facts in its name.** Naming a version renames its file. There is no list that could go out of step with the files. The JSON inside is packed with LZFSE, about a tenth of the game's file.

**The game's pictures come with the app.** They are the ones in `app/assets`, at 48 by 48 in one WebP sheet of 370 KB. The design had a setting for where Silksong is installed. It isn't needed, so it went.

**The pictures are packed on the Mac that builds.** `scripts/pack.py` reads `data/things.tsv` and the browser editor's `app/assets`, and makes the sheets and the icon. So the repo holds each picture once. After a new version of Silksong, `extract.py` refreshes `app/assets`, and new things need a line in `data/things.tsv`.

**Strong color is only for three moments.** The overview, "saved, and your old save is kept" and the first start have large tiles, big numbers and motion. Editing has a calm panel, plain rows and one lilac accent, and nothing moves between a change and its value. A change that isn't saved, a number that was refused and a damaged file are always told in words too.

**The window answers the Command keys itself.** In about 1 of 100 starts the menu of macOS ignored them until the menu was opened once. Now the window looks a key up in the same list that fills the menu.

**A check runs again only when something it reads has changed.** `./check` asks for each part whether it has passed on exactly these files, tools and system before. If so, that proof still holds, and it isn't made again. `./check --fresh` believes nothing and runs everything. On GitHub only what this Mac can't prove is checked: that a fresh clone builds and passes on another Mac.

**The tests hand in the time.** The editor waits for a second here and ten seconds there, and a test that really waits proves no more than one whose clock jumps. So `Slot` and `Session` get their clock from outside. Killed editors are tested on pictures of the folder at each step, and a few editors that are really killed show that the pictures are true.

**The app is compiled as three libraries and a window.** The tests are linked with the same three libraries, so they run the code that ships. After a change inside a function, only its own library is compiled again. The program is 84 KB larger than when it was compiled in one piece.
