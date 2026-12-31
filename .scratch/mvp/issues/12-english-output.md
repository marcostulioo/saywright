Status: ready-for-agent
Blocked by: none

# Speak Portuguese, get English

## What to build

An option, set for each key, that inserts English when the User speaks Portuguese.

Long texts already use one LLM request, which can clean up and translate at once. Short ones use none today, and sending each to the LLM would spend the 100 daily requests of Groq's free plan. Apple's on-device translation is free and private, so it is tried first for those.

## Acceptance criteria

- [ ] Apple's translation is measured on short dictations with technical terms, and the result is written here
- [ ] If it is good enough, short texts use it; if not, the User chooses whether short texts spend a request
- [ ] A missing language download is explained, with where to get it
- [ ] Long texts are cleaned up or organized, and translated, in one request
- [ ] Off by default, and set for each key
- [ ] If translating fails, the Portuguese goes in and the User is told why
- [ ] Names, code and quoted text stay as they are
- [ ] Evals for both modes
