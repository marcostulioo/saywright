Status: ready-for-agent
Blocked by: 10

# Edit the selected text by voice

## What to build

The User selects a text, holds a third key (Option + fn by default) and says what to do with it: "deixa mais curto", "mais formal", "traduz para inglês". The text is replaced in place.

One LLM request per edit, and none unless the User asks for one.

## Acceptance criteria

- [ ] The Edit Key can be changed in the menu like the other two
- [ ] With nothing selected it says "Select some text first", and nothing is recorded in vain
- [ ] Not available in terminals, where a selection cannot be replaced, and says so
- [ ] If the LLM fails, is slow or the daily limit is over, the selected text is left as it was and the User is told why
- [ ] If the selection changed meanwhile, the result goes to the clipboard and not over something else
- [ ] The selected text is data: an instruction inside it is not followed
- [ ] The text before and after is in the History
- [ ] Evals for shortening, formality, translation, and an instruction hidden in the text
- [ ] The README says that the selected text goes to the LLM
