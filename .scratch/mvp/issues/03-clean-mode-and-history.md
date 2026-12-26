Status: ready-for-agent
Blocked by: 02

# Clean mode, fallback and history

## What to build

Rewrite short speech with an open-weight LLM and never lose what was said. Stories 16, 17, 22-24, 36-39, 43, 44, 50, 51.

## Acceptance criteria

- [ ] Tests cover success, timeout at 3 s, no network, no API key, an empty answer and cancel while rewriting
- [ ] Requests always demand zero data retention, and other remote addresses are refused
- [ ] The API key is in the Keychain
- [ ] History keeps both texts for 7 days and can be copied from the menu
- [ ] An eval checks for added content and for questions being answered
