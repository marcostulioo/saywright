Status: ready-for-agent
Blocked by: 06

# Close the gaps with similar apps

## What to build

The small features that Wispr Flow, superwhisper, Handy and others share and Saywright lacks.

## Acceptance criteria

- [x] Language: Portuguese, English or automatic
- [x] Automatic structuring only in terminals; other apps get cleaned text unless the User presses Tab
- [x] The last Dictation can be inserted again: hold the dictation key and press V
- [x] Microphone choice, falling back to the system's when it is unplugged
- [x] Start and stop sounds, which can be turned off
- [x] Launch at login

Text expansion needs nothing new: a Personal Dictionary line such as `me@example.com: my email` already does it.

Left out: editing selected text by voice, since a CLI prompt has no selection to read, and custom prompts per app.
- [ ] Checked by hand in the real app
