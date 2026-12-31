Status: ready-for-agent
Blocked by: none

# Snippets

## What to build

The User keeps texts they repeat, such as a signature, a link or standing instructions for an agent, in a plain text file. Saying the name of one inserts its text.

It uses no LLM and no network, so it costs nothing of the daily limit.

The Personal Dictionary already expands a term inside a sentence (`me@example.com: my email`), on one line. A Snippet has many lines, and only counts when its name is all that was said, so a sentence that happens to contain the name is never replaced.

## Acceptance criteria

- [x] A text file, opened from the menu, with a name in brackets above each text; a name can have variants
- [x] The name matches whatever its capitals, accents and punctuation
- [x] A sentence that contains the name goes in as it was said
- [x] The LLM is never used for a Snippet, not even after Tab
- [x] Names are hints for the speech model, and are never sent to the LLM
- [x] Changes to the file apply to the next Dictation
- [x] The rules of the Target still hold: one line in a terminal, small parts in Claude Code and Codex
- [ ] Checked by hand in the real app

With the real Whisper and a synthetic voice, 10 of 10 names were recognized with the names as hints, and 8 of 10 without them.
