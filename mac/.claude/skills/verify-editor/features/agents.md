# Agents

An agent sees what the window shows and does what a user does, through a file only this user can open.

## Sub-features

- `state`, `press`, `click`, `type`, `key`, `hover`, `screenshot`
- `cua start` and `cua stop`

## How to get to it (user POV)

Start the app, then `silksong state`.

## Driving it with drive.py

`run agents`. It checks who may open the socket, that no network port is open, that slow or silent callers hold nobody up, that 60 callers at once all get an answer, and that cua-driver starts, stops, and doesn’t outlive the editor.

## Gotchas

- cua-driver isn’t part of the app. Without it in Applications, only `cua start` fails.
- A socket’s path may have 104 letters, so this copy keeps its data in a short place.
