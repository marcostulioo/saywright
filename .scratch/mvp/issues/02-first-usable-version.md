Status: ready-for-agent
Blocked by: None; the key is configurable, so 01 can change the default later

# Dictate the Original Text into the focused app

## What to build

Key, microphone, local Whisper, voice indicator and insertion, end to end, without an LLM. Stories 1-15, 30-35, 40, 41, 47-49.

## Acceptance criteria

- [x] Engine tests cover hold, tap, Esc, another key, no speech, transcription failure and line-by-line insertion
- [ ] The app builds and is signed with one script, and keeps its permissions after a rebuild
- [x] Audio is never written to disk
- [x] The voice indicator shows every state
- [x] Whisper exits after 10 idle minutes
- [ ] Checked by hand in the real app: key, microphone, focus, Claude Code, Codex and another app
