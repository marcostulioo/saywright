Status: ready-for-agent
Blocked by: none

# Prototype: read the selected text

## What to build

A throwaway program that answers: can the selected text be read and replaced in the apps the User works in, and how?

Accessibility first, since it does not touch the clipboard. ⌘C with the clipboard restored afterwards, where that gives nothing.

## Acceptance criteria

- [ ] A table with the result of both ways in a browser field, Google Docs, Notes, VS Code and Slack
- [ ] What happens with nothing selected: some editors copy the whole line on ⌘C
- [ ] What happens with text that can be selected but not changed, such as a web page
- [ ] Whether formatting survives the replacement
- [ ] The verdict written here, and the approach for 11 chosen
