# Keyboard and VoiceOver

Everything can be done without a mouse, and everything has a name.

## Sub-features

- Tab goes around: slots, Find, buttons, board, versions
- arrows on the board, space or Return to press
- every control and tile has a name, and is where it says
- a panel keeps VoiceOver inside

## How to get to it (user POV)

Tab, or VoiceOver with ⌘F5.

## Driving it with drive.py

`run keyboard-and-voiceover`. `keyboard.png` shows the ring. It reads the same tree VoiceOver reads, and asks what is under the middle of each element.

## Gotchas

- VoiceOver itself isn’t started, because it would talk to the user.
- VoiceOver is another program, and asks about an element some time after it got the list. The board once made new elements for each question, so from inside everything looked right, and VoiceOver found no tiles. The check now also looks whether each element is still there later.
