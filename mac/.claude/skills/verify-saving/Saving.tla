------------------------------- MODULE Saving -------------------------------
(* Saving one slot while the game, other editors, a full disk and crashes    *)
(* get in the way. Every action below is one system call, or one step that   *)
(* nothing else can see into. The names in brackets are in                   *)
(* Sources/Files/Slot.swift.                                                 *)
EXTENDS Naturals, FiniteSets, TLC

CONSTANTS Editors,    \* windows and command lines, each saving once
          GameSaves,  \* how often the game saves
          Crashes,    \* how many editors die, at any step
          Broken      \* the guard that is taken away, or "none"

(* What a file can hold. Game saves are numbered in order.                   *)
None == <<"none", 0>>
Half == <<"half", 0>>
Game(n) == <<"game", n>>            \* Game(0) is there at the start
Mine(e) == <<"mine", e>>
IsGame(c) == c[1] = "game"

VARIABLES
  slot,      \* what user1.dat holds
  temp,      \* what the editor's own file beside it holds
  for,       \* that file's name: whose it is, new or back, what goes in, what should come out
  store,     \* the versions kept
  pc, base,  \* where each editor is, and the save it showed its user
  knows,     \* the newest game save behind what that user saw
  result,    \* what that user was told
  lock,      \* who holds the lock on the folder
  full,      \* the disk is full
  game,      \* idle, opened (nothing is written yet), writing (its file is emptied) or moving (the old one is set aside)
  gameIn,    \* where the file that the game has open is now: slot, temp, gone or no
  saved, last, \* the game's saves so far, and the newest one it has not replaced itself
  taken,     \* everything editors took out of the slot and did not put back
  crashes, gaveUp
vars == <<slot, temp, for, store, pc, base, knows, result, lock, full, game, gameIn,
          saved, last, taken, crashes, gaveUp>>
gameVars == <<game, gameIn, saved, last, gaveUp>>
Nobody == <<"nobody", "none", None, None>>

Init ==
  /\ slot = Game(0) /\ temp = None /\ for = Nobody /\ store = {}
  /\ pc = [e \in Editors |-> "open"] /\ base = [e \in Editors |-> None]
  /\ knows = [e \in Editors |-> 0] /\ result = [e \in Editors |-> "none"]
  /\ lock = "free" /\ full = FALSE
  /\ game = "idle" /\ gameIn = "no" /\ saved = 0 /\ last = Game(0)
  /\ taken = {} /\ crashes = 0 /\ gaveUp = FALSE

----------------------------------------------------------------------------
(* The game saves in one of three ways.                                      *)
NextSave == Game(saved + 1)
Replaced == IF slot = last THEN None ELSE last

GameReplaces ==                     \* writes a new file and renames it over the slot
  /\ game = "idle" /\ saved < GameSaves
  /\ slot' = NextSave /\ last' = NextSave /\ saved' = saved + 1
  /\ UNCHANGED <<temp, for, store, pc, base, knows, result, lock, full, game, gameIn, taken, crashes, gaveUp>>
GameMoves ==                        \* renames the old file to .bak, and then the new one into place
  /\ game = "idle" /\ saved < GameSaves /\ slot # None
  /\ slot' = None /\ last' = Replaced /\ game' = "moving"
  /\ UNCHANGED <<temp, for, store, pc, base, knows, result, lock, full, gameIn, saved, taken, crashes, gaveUp>>
GameMoved ==
  /\ game = "moving"
  /\ slot' = NextSave /\ last' = NextSave /\ saved' = saved + 1 /\ game' = "idle"
  /\ UNCHANGED <<temp, for, store, pc, base, knows, result, lock, full, gameIn, taken, crashes, gaveUp>>
GameOpens ==                        \* opens the file, empties it, and then writes. Three steps, even with O_TRUNC
  /\ game = "idle" /\ saved < GameSaves /\ slot # None
  /\ game' = "opened" /\ gameIn' = "slot"
  /\ UNCHANGED <<slot, temp, for, store, pc, base, knows, result, lock, full, saved, last, taken, crashes, gaveUp>>
GameEmpties ==
  /\ game = "opened" /\ game' = "writing"
  /\ slot' = IF gameIn = "slot" THEN Half ELSE slot
  /\ temp' = IF gameIn = "temp" THEN Half ELSE temp
  /\ taken' = IF gameIn = "temp" THEN (taken \ {temp}) \cup {Half} ELSE taken
  /\ last' = IF last = (CASE gameIn = "slot" -> slot [] gameIn = "temp" -> temp [] OTHER -> None) THEN None ELSE last
  /\ UNCHANGED <<for, store, pc, base, knows, result, lock, full, gameIn, saved, crashes, gaveUp>>
GameWrites ==
  /\ game = "writing"
  /\ slot' = IF gameIn = "slot" THEN NextSave ELSE slot
  /\ temp' = IF gameIn = "temp" THEN NextSave ELSE temp
  /\ taken' = IF gameIn = "temp" THEN (taken \ {Half}) \cup {NextSave} ELSE taken
  /\ last' = NextSave /\ saved' = saved + 1 /\ game' = "idle" /\ gameIn' = "no"
  /\ UNCHANGED <<for, store, pc, base, knows, result, lock, full, crashes, gaveUp>>
GameDies ==                         \* in the middle of a save. It may be started again
  /\ game # "idle"
  /\ game' = "idle" /\ gameIn' = "no" /\ gaveUp' = (gaveUp \/ game # "opened")
  /\ UNCHANGED <<slot, temp, for, store, pc, base, knows, result, lock, full, saved, last, taken, crashes>>

DiskChanges ==
  /\ full' = ~full
  /\ UNCHANGED <<slot, temp, for, store, pc, base, knows, result, lock, taken, crashes, gameVars>>

----------------------------------------------------------------------------
Go(e, s) == pc' = [pc EXCEPT ![e] = s]
Tell(e, r) == result' = [result EXCEPT ![e] = r]
(* The newest game save that somebody has seen who sees this. Only the game  *)
(* leaves a slot empty or broken, so that is its newest word too. Whoever    *)
(* sees somebody's edit knows what that editor knew.                         *)
RECURSIVE Newest(_)
Newest(c) == CASE IsGame(c) -> c[2]
               [] c[1] = "mine" -> IF base[c[2]][1] = "mine" THEN Newest(base[c[2]]) ELSE knows[c[2]]
               [] OTHER -> saved

Open(e) ==                          \* [open] and show it. A file the game is still writing can't be read
  /\ pc[e] = "open" /\ ~(gameIn = "slot" /\ game = "writing")
  /\ base' = [base EXCEPT ![e] = slot] /\ knows' = [knows EXCEPT ![e] = Newest(slot)]
  /\ Go(e, "keep")
  /\ UNCHANGED <<slot, temp, for, store, result, lock, full, taken, crashes, gameVars>>
Keep(e) ==                          \* [Versions.keep] No saving before this has worked
  /\ pc[e] = "keep" /\ (~full \/ Broken = "keep nothing")
  /\ store' = IF Broken = "keep nothing" THEN store ELSE store \cup ({base[e]} \ {None})
  /\ Go(e, "ready")
  /\ UNCHANGED <<slot, temp, for, base, knows, result, lock, full, taken, crashes, gameVars>>

Lock(e) ==                          \* [locked] flock on the folder. macOS lets go of it when an editor dies
  /\ pc[e] = "ready" /\ (lock = "free" \/ Broken = "no lock")
  /\ lock' = e /\ Go(e, IF temp = None \/ Broken = "ignore leftovers" THEN "keepMine" ELSE "rest")
  /\ UNCHANGED <<slot, temp, for, store, base, knows, result, full, taken, crashes, gameVars>>
KeepMine(e) ==                      \* [Versions.keep] The edit becomes a version before it goes in
  /\ pc[e] = "keepMine"
  /\ IF full THEN Go(e, "unlock") /\ Tell(e, "not saved") /\ UNCHANGED store
     ELSE Go(e, "write") /\ store' = store \cup {Mine(e)} /\ UNCHANGED result
  /\ UNCHANGED <<slot, temp, for, base, knows, lock, full, taken, crashes, gameVars>>
Write(e) ==                         \* [write] under another name, flush, and rename to the name settle looks for
  /\ pc[e] = "write"
  /\ IF full THEN Go(e, "unlock") /\ Tell(e, "not saved") /\ UNCHANGED <<slot, temp, for, taken>>
     ELSE IF Broken = "write in place"
     THEN Go(e, "writing") /\ slot' = Half /\ taken' = taken \cup {slot} /\ UNCHANGED <<temp, for, result>>
     ELSE Go(e, "swap") /\ temp' = Mine(e) /\ for' = <<e, "new", Mine(e), base[e]>> /\ UNCHANGED <<slot, taken, result>>
  /\ UNCHANGED <<store, base, knows, lock, full, crashes, gameVars>>
WriteOn(e) ==                       \* only when it writes in place
  /\ pc[e] = "writing"
  /\ slot' = Mine(e) /\ Tell(e, "saved") /\ Go(e, "unlock")
  /\ UNCHANGED <<temp, for, store, base, knows, lock, full, taken, crashes, gameVars>>

(* [settle] The same steps finish a save, and mend one that a crash cut      *)
(* short. They start from the file beside the slot and its name alone:       *)
(* holds what goes in: not swapped yet. Holds what should come out: done.    *)
(* Holds anything else: somebody was there meanwhile, and that goes back.    *)
Owner == for[1]
Kind == for[2]
GoesIn == for[3]
ComesOut == for[4]
Done(e) == IF Owner = e THEN "unlock" ELSE "keepMine"

(* An empty slot or a broken save is the game's newest word. Whoever saw     *)
(* that, and still finds it when their own save goes in, is not behind.      *)
Seen == [knows EXCEPT ![Owner] = saved]
Stays == slot = None /\ Kind = "new" /\ ComesOut # None /\ Broken # "fill the gap"
Swap(e) ==                          \* [exchange] renamex_np: RENAME_SWAP, or RENAME_EXCL when the slot is empty
  /\ pc[e] = "swap" /\ ~Stays
  /\ slot' = temp /\ temp' = slot
  /\ taken' = (taken \ {temp}) \cup ({slot} \ {None})
  /\ gameIn' = CASE gameIn = "slot" -> "temp" [] gameIn = "temp" -> "slot" [] OTHER -> gameIn
  /\ for' = IF slot = None THEN Nobody ELSE for
  /\ Go(e, IF slot = None THEN Done(e)
           ELSE IF Broken = "never look" \/ (Broken = "look once" /\ Kind = "back") THEN "drop" ELSE "rest")
  /\ IF (slot = None \/ Broken = "never look") /\ Owner = e /\ Kind = "new"
     THEN Tell(e, "saved") ELSE UNCHANGED result
  /\ knows' = IF slot = None /\ Kind = "new" THEN Seen ELSE knows
  /\ UNCHANGED <<store, base, lock, full, crashes, game, saved, last, gaveUp>>
StayOut(e) ==                       \* The user saw a save and the game has put it away: the edit doesn't fill the gap
  /\ pc[e] = "swap" /\ Stays
  /\ Go(e, "rest")
  /\ UNCHANGED <<slot, temp, for, store, base, knows, result, lock, full, taken, crashes, gameVars>>
Rest(e) ==                          \* [rest] longer than the game needs from opening a file to emptying it
  /\ pc[e] = "rest" /\ (~(game = "opened" /\ gameIn = "temp") \/ Broken = "no rest")
  /\ Go(e, "look")
  /\ UNCHANGED <<slot, temp, for, store, base, knows, result, lock, full, taken, crashes, gameVars>>
Look(e) ==
  /\ pc[e] = "look"
  /\ temp = Half => (gameIn # "temp" \/ Broken = "never wait")  \* [patience] while the game is writing it
  /\ LET say(r) == IF Owner = e /\ Kind = "new" THEN Tell(e, r) ELSE UNCHANGED result IN
     CASE temp = GoesIn   -> Go(e, IF Kind = "new" THEN "drop" ELSE "swap") /\ say("changed meanwhile")
       [] temp = ComesOut -> Go(e, "keepOut") /\ say("saved")
       [] OTHER           -> Go(e, IF Broken = "never put back" THEN "keepOut" ELSE "turn") /\ say("changed meanwhile")
  /\ knows' = IF temp = Half /\ temp = ComesOut /\ Kind = "new" THEN Seen ELSE knows
  /\ UNCHANGED <<slot, temp, for, store, base, lock, full, taken, crashes, gameVars>>
KeepOut(e) ==                       \* [Versions.keep]
  /\ pc[e] = "keepOut"
  /\ store' = IF full \/ Broken = "keep nothing" THEN store ELSE store \cup {temp}
  /\ Go(e, "drop")
  /\ UNCHANGED <<slot, temp, for, base, knows, result, lock, full, taken, crashes, gameVars>>
Turn(e) ==                          \* [turn] rename: what came out goes in, and what went in should come out
  /\ pc[e] = "turn"
  /\ for' = <<Owner, "back", temp, GoesIn>> /\ Go(e, "swap")
  /\ UNCHANGED <<slot, temp, store, base, knows, result, lock, full, taken, crashes, gameVars>>
Drop(e) ==                          \* [drop] unlink, but never a save that isn't kept
  /\ pc[e] = "drop"
  /\ IF temp \in store \cup {None} \/ Broken \in {"drop unkept", "keep nothing", "never look"}
     THEN /\ temp' = None /\ for' = Nobody
          /\ gameIn' = IF gameIn = "temp" THEN "gone" ELSE gameIn
          /\ Go(e, Done(e)) /\ UNCHANGED result
     ELSE /\ UNCHANGED <<temp, for, gameIn>>          \* left there for the next start
          /\ Go(e, "unlock") /\ IF Owner = e THEN UNCHANGED result ELSE Tell(e, "not saved")
  /\ UNCHANGED <<slot, store, base, knows, lock, full, taken, crashes, game, saved, last, gaveUp>>
Unlock(e) ==
  /\ pc[e] = "unlock"
  /\ lock' = IF lock = e THEN "free" ELSE lock
  /\ Go(e, "end")
  /\ UNCHANGED <<slot, temp, for, store, base, knows, result, full, taken, crashes, gameVars>>

Crash(e) ==                         \* kill -9 at any step. The other editors find what is left
  /\ crashes < Crashes /\ pc[e] \notin {"open", "end"}
  /\ crashes' = crashes + 1 /\ Go(e, "end")
  /\ lock' = IF lock = e THEN "free" ELSE lock
  /\ UNCHANGED <<slot, temp, for, store, base, knows, result, full, taken, gameVars>>

Next ==
  \/ GameReplaces \/ GameMoves \/ GameMoved \/ GameOpens \/ GameEmpties \/ GameWrites \/ GameDies \/ DiskChanges
  \/ \E e \in Editors : Open(e) \/ Keep(e) \/ Lock(e) \/ KeepMine(e) \/ Write(e) \/ WriteOn(e) \/ Swap(e) \/ StayOut(e)
                        \/ Rest(e) \/ Look(e) \/ KeepOut(e) \/ Turn(e) \/ Drop(e) \/ Unlock(e) \/ Crash(e)
Spec == Init /\ [][Next]_vars
Same == Permutations(Editors)

----------------------------------------------------------------------------
(* Only the game can leave the slot half written, never an editor.           *)
AlwaysWhole == slot = Half => gameIn = "slot" \/ gaveUp

(* Everything an editor took out of the slot is a version, or is still in    *)
(* its file for the next start.                                              *)
NothingDropped == taken \subseteq store \cup {temp}

(* "Saved" means the save before it is kept.                                 *)
BeforeIsKept == \A e \in Editors : result[e] = "saved" => base[e] \in store \cup {None}

(* The game's newest save is in the slot, kept, or in the file beside it.    *)
GameIsKept == last # None => last \in store \cup {slot, temp}

(* When nobody is busy, the slot is not behind the game: it holds the game's *)
(* newest save, or an edit by somebody who had seen that one.                *)
GameIsSeen ==
  (temp = None /\ lock = "free" /\ game = "idle" /\ last # None /\ slot \notin {None, Half})
    => Newest(slot) >= last[2]
=============================================================================
