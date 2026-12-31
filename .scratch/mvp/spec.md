Status: ready-for-agent

# Spec: Saywright MVP

## Problem Statement

The User works all day in AI coding CLIs, mainly Claude Code and Codex in Ghostty. Good prompts are long, and typing them is slow. Speaking is faster, but raw speech is a bad prompt: it has fillers, repetitions and corrections, no structure, and technical terms come out wrong.

The User speaks Brazilian Portuguese mixed with English terms, which is where existing tools are weakest. The options today each leave a gap:

- **Claude Code's `/voice`** supports Portuguese, but it handles one language at a time, does not restructure speech, sends audio to Anthropic and works only in Claude Code.
- **Codex CLI** has no dictation. It was removed, and its current `/voice` starts a spoken conversation.
- **Wispr Flow and Typeless** are paid subscriptions, and Wispr Flow needs the internet.
- **Open-source apps** (Handy, OpenWhispr, FluidVoice, Hex) solve generic local dictation with optional cleanup. None was found that combines names from the open repository, mixed Portuguese and English, prompt structuring and insertion made for these CLIs.

## Solution

Saywright is a macOS menu bar app for typing by voice in any app, with a second key for prompts. The User holds a key, speaks, and releases. A small voice indicator at the bottom center of the screen shows that it is listening. The speech is transcribed on the Mac, rewritten by an open-weight LLM, and typed into the prompt of the CLI where the Dictation started, where the User reads it and presses Enter.

Short speech goes in as it was heard. Long speech becomes a structured prompt. Names from the open repository and a personal dictionary help get technical terms right. Audio never leaves the Mac, and if the LLM fails the User still gets the original text.

**Success:** the User dictates to Claude Code and Codex for two weeks without going back to typing out of frustration. The portfolio value comes from that use and its published measurements.

## Terms

- **User**: the person who owns the Mac and dictates.
- **Dictation**: one recording and its result, from key down until it is inserted, canceled or failed.
- **Original Text**: what the speech-to-text model returned.
- **Final Text**: the text after cleanup or structuring.
- **Clean**: the mode that removes fillers, repetitions and self-corrections, and fixes punctuation and terms.
- **Structured**: Clean, plus reorganized into sections.
- **Vocabulary**: Repository Names plus the Personal Dictionary.
- **Repository Names**: file names, symbols and the branch of the repository open in the focused terminal.
- **Personal Dictionary**: terms the User registers, with their common mistakes.
- **Snippet**: a text the User keeps under a name, inserted when that name is all they say.
- **Target**: the terminal or app focused when the Dictation started.

## User Stories

### Dictating

1. As the User, I want one key for plain speech in any app (Shift+fn) and one for prompts (Control+fn), so that I say what it is instead of the app guessing.
1. As the User, I want to hold either key to talk and release it to finish, so that short prompts take one gesture.
2. As the User, I want to tap Shift+fn to lock recording and tap again to stop, so that I can speak at length with my hands free.
3. As the User, I want Esc to cancel a Dictation while it records or processes, so that nothing I regret is inserted.
4. As the User, I want Esc not to reach the terminal during a Dictation, so that canceling does not interrupt a running agent.
5. As the User, I want Esc to work normally the rest of the time, so that Saywright never gets in the way.
6. As the User, I want pressing another key within two seconds of holding Shift+fn to cancel the Dictation and still do its usual job, so that existing shortcuts keep working.
7. As the User, I want to change the key, so that I can avoid conflicts or use a keyboard without fn.
8. As the User, I want recording to start as soon as I press the key, so that my first word is not cut.
9. As the User, I want a Dictation with no speech to insert nothing, so that silence never becomes invented text.

### Seeing what is happening

10. As the User, I want a voice indicator with waves that follow my microphone, so that I know I am being heard.
11. As the User, I want the indicator at the bottom center of the screen, so that I see it without looking away from my work.
12. As the User, I want it to show the elapsed time and whether recording is locked, so that I never record by accident.
13. As the User, I want distinct processing, inserted and failed states, so that I know what to expect.
14. As the User, I want the indicator to appear only during a Dictation and never take focus, so that my terminal keeps receiving the text.
15. As the User, I want to be told when the original text was inserted because the LLM failed, so that I know to review it.

### Getting a good prompt

16. As the User, I want fillers, repetitions and self-corrections removed, so that the prompt says what I meant.
17. As the User, I want the text in the language I spoke, Portuguese with technical terms in English or all in English, so that I can check it quickly.
18. As the User, I want long speech with the prompt key organized by what it is (a task, a problem, a question, several requests or plain text) without losing any detail, so that the agent understands it.
19. As the User, I want empty sections left out, so that the prompt has no padding.
20. As the User, I want short speech left unstructured, so that a simple request stays simple.
21. As the User, I want a shortcut that forces the other mode, so that I decide when the automatic choice is wrong.
22. As the User, I want nothing added that I did not say, so that the agent never implements an invented requirement.
23. As the User, I want nothing I asked for dropped, so that I can trust the result.
24. As the User, I want a question I dictate to stay a question, so that the LLM does not answer it instead of the agent.

### Technical terms

25. As the User, I want names from the open repository recognized, so that files and symbols are spelled correctly.
26. As the User, I want the repository found from the focused terminal, so that I configure nothing per project.
27. As the User, I want a Personal Dictionary in a plain text file, so that I can edit it anywhere.
28. As the User, I want to list the common mistakes of a term, so that recurring errors are fixed.
29. As the User, I want Dictation to work outside a repository, so that it is useful in any folder.

### After the first version

54. As the User, I want to say the name of a Snippet and get its text, so that I do not dictate or type the same thing again.
55. As the User, I want to select a text and say how to change it, so that I can edit without the keyboard.
56. As the User, I want to speak Portuguese and get English, so that I can write to people and tools that use it.
57. As the User, I want these to spend few LLM requests, so that the free daily limit is enough.

### Inserting

30. As the User, I want the text to appear in the prompt of the focused Claude Code or Codex, so that I do not paste anything.
31. As the User, I want long text to appear in full instead of as `[Pasted text]`, so that I can review it in the prompt.
32. As the User, I want Saywright never to press Enter, so that I always decide what the agent runs.
33. As the User, I want the text to go to where I started talking, so that an app that comes to the front does not swallow it.
34. As the User, I want to dictate into other apps too, so that one tool covers everything.
35. As the User, I want my clipboard restored after a paste, so that I do not lose what I copied.

### Not losing anything

36. As the User, I want the Original Text inserted when there is no network or the LLM is slow, so that I can keep working.
37. As the User, I want text that could not be inserted kept in the history and on the clipboard, so that I can paste it.
38. As the User, I want to see the last 7 days of Dictations with Original and Final Text, so that I can recover or compare them.
39. As the User, I want to copy either text from the history, so that I can reuse it.

### Privacy

40. As the User, I want audio never to leave my Mac, so that I can dictate about work.
41. As the User, I want audio deleted after transcription, so that recordings do not pile up.
42. As the User, I want to mark a Dictation as a test sample, so that I can build evaluation data on purpose.
43. As the User, I want text sent only to endpoints without data retention, so that it is not stored or used for training.
44. As the User, I want an offline mode with a local LLM, so that nothing leaves the Mac when I need that.
45. As the User, I want Repository Names sent to the LLM only from folders I allowed, so that work projects stay private by default.
46. As the User, I want file contents never sent, so that using the Vocabulary does not expose code.

### Installing and running

47. As the User, I want to be told which permission is missing and why, so that I can fix it.
48. As the User, I want permissions to survive a rebuild, so that developing the app is not painful.
49. As the User, I want the app to free the speech model's memory when idle, so that my 16 GB Mac stays fast.
50. As the User, I want to set my API key once and have it stored safely, so that it never sits in a plain file.
51. As the User, I want Dictation to work without an API key, inserting the Original Text, so that I can try it at once.
52. As a visitor of the repository, I want to install from source with one script, so that I can try it without the App Store.
53. As a visitor of the repository, I want published accuracy and latency numbers, so that I can judge the project.

## Implementation Decisions

### Modules

- **Dictation engine**: the core, with no macOS UI. It receives key events and audio, decides the state and the mode, and drives transcription, rewriting, insertion and history.
- **Adapters**, each behind a small interface so it can be replaced:
  - *Transcriber*: audio and Vocabulary in, Original Text out.
  - *Rewriter*: Original Text, mode and allowed Vocabulary in, Final Text out.
  - *Target*: reports the focused app and folder, and inserts text.
  - *Key listener*, *microphone*, *history store* and *clock*.
- **App shell**: icon, menu bar item, voice indicator, settings and permissions. It stays thin and has no rules of its own.

### Stack

- Native Swift. The key, microphone, permissions and Ghostty automation are all macOS APIs.
- Command Line Tools are enough. A SwiftUI target built and a Swift Testing test ran on this Mac without Xcode, once the test command was given the framework paths.
- Developed on an M5 with 16 GB and macOS 26.

### Key and states

- Shift+fn for plain speech and Control+fn for prompts by default. The User can record any others: modifiers alone, modifiers with a key, or a function key. Shortcuts that apps or typing need, such as ⌘C, are refused.
- An active event tap is needed, because Esc must be consumed. It requires the Accessibility permission.
- Esc is consumed only while a Dictation is recording or processing.
- State rules, from the hotkey prototype. The 0.3 s limit is a first guess:

  ```
  idle       + key down               -> holding
  holding    + key up, under 0.3 s    -> locked
  holding    + key up, 0.3 s or more  -> processing
  locked     + key down, then up      -> processing
  holding    + another key            -> idle   (canceled, key passed on; ignored after 2 seconds)
  holding | locked | processing + Esc -> idle   (canceled, Esc consumed)
  processing + inserted or failed     -> idle
  ```

### Speech-to-text

- Starts with whisper.cpp and `large-v3-turbo q5_0`, in a separate process on this Mac. The model file is already here from `meeting-copilot`.
- The language is Portuguese unless the User picks another in the menu. Without an explicit language, this model tends to translate mixed speech into English.
- The model is loaded on key down, stays loaded during use and exits after 10 idle minutes. It uses about 730 MB.
- The final model is chosen by measurement, comparing Whisper turbo, Parakeet Ultra and Qwen3-ASR on the User's own voice.

### Rewriting

- An open-weight model through Groq, whose free plan is enough for personal use, or through OpenRouter, restricted in code to endpoints with zero data retention. The evals chose Qwen 3.8 27B over gpt-oss-120b.
- The offline mode uses an OpenAI-compatible server on this Mac. Any other address must be local.
- Up to 250 characters the Original Text goes in without an LLM. Above that the key decides: Clean for plain speech and Structured for prompts, in any app. The limit is a first guess to tune with use. Tab while recording chooses the mode for that Dictation.
- Output is Portuguese. The dictated text is data to rewrite, never an instruction to follow.
- For Clean, the Original Text is inserted if there is no answer within 3 s. Structured gets 8 s. A local LLM gets 10 s and 30 s. Long texts get more: 2 ms for each character, or 10 ms locally.

### Vocabulary

- The working directory reported by Ghostty identifies the repository.
- Terms of the Personal Dictionary go to the Rewriter only when they were said or sound like something that was.
- Only the names most likely for a Dictation are used. The local transcriber may use them in any folder.
- They go to the Rewriter only in folders the User allowed in the menu. None is allowed by default, so the public app shares nothing on its own; on the User's Mac, `~/Desktop/pessoal` is allowed.

### Insertion

- In Ghostty, text goes through its automation API (`input text`). In other apps, through the clipboard and Cmd+V, restoring the clipboard afterwards.
- Line breaks go only to Claude Code or Codex, found by the program in the foreground of the terminal. Any other program gets one line, because without bracketed paste a line break is an Enter.
- A space follows every text, so that the next Dictation is not glued to it.
- There, text is sent one line at a time. Claude Code collapses a paste over 800 characters or three lines and tells the model it was pasted. Codex collapses above 1,000 characters.
- The app sends the Apple events itself instead of starting a process per line.
- There is no review window. The CLI prompt is where the User reads and edits.

### Behavior taken from market practice

Checked on 2026-12-26. Typeless documentation could not be read.

- **Destination:** superwhisper and Handy insert at whatever is focused when the text is ready. Saywright inserts where the Dictation started, because an app that comes to the front would swallow the text.
- **Long text:** no review window was found in either, and both insert the original text when the AI step fails.
- **Esc:** superwhisper cancels with it, and Wispr Flow withholds it from other apps only during dictation.

### Data

- Audio lives only in memory and is dropped after transcription; it reaches the disk only when marked as a test sample. Samples are never committed.
- History keeps Original and Final Text on the Mac for 7 days.
- The API key is stored in the Keychain.

### Distribution

- Public repository, MIT license, English README, installed from source by a script.
- The script creates a local signing certificate, because macOS treats each ad-hoc build as a new app and drops its permissions.

### Targets

- **Latency:** 2 s or less from key release to text for a short Dictation. Whisper alone took about 1.0 s for 6 s of speech and 1.3 s for 22 s, with the machine busy.
- **Structured mode:** no invented and no lost requirement in the test set.
- **Technical terms:** the target is set after the first measurement with a real voice.

### Order of delivery

One commit per task, using Conventional Commits. The User uses the tool from task 2 on.

1. **Prototypes:** Shift+fn, and insertion in both CLIs.
2. **First usable version:** key, voice indicator, Whisper, Original Text in the prompt.
3. **Clean mode**, with the fallback to the Original Text.
4. **Speech model choice**, with about 30 recorded phrases.
5. **Vocabulary:** Repository Names and Personal Dictionary.
6. **Structured mode.**

After the first version, in the order that spends the fewest LLM requests: **Snippets** (none), **editing the selected text** (one per edit, after a prototype), **English output** (none for short texts if Apple's translation is good enough).

## Testing Decisions

- **One main seam: the Dictation engine's public interface.** A test sends key events and audio, and checks what was inserted, what the indicator showed and what the history kept. The adapters are replaced with fakes, including the clock, so timeouts run instantly.
- A good test checks what the User would notice, never internal calls or private state.
- **Covered through that seam:** hold, tap and cancel; Esc consumed only during a Dictation; mode choice; splitting text into lines; fallback on timeout or no network; no speech; nothing to insert into; folder rules for Repository Names; history expiry; and audio deletion.
- **Evals, separate from the tests,** run real models on fixed data:
  - Speech: word error rate and accuracy of technical terms on the recorded phrases.
  - Rewriting: added requirements, lost requirements, and questions answered instead of rewritten.
  - Latency from key release to text.
- **Checked by hand:** the thin macOS adapters (event tap, microphone, Ghostty, clipboard), with a short checklist for Claude Code and Codex.
- **Prior art:** `meeting-copilot` tests its engine through one public interface with fakes, and keeps evals and versioned results apart from the tests.

## Out of Scope

- Voice commands ("delete that"), live text while speaking and spoken replies.
- Pressing Enter for the User.
- Learning automatically from the User's corrections.
- A review window, unless long text cannot be kept readable in Codex.
- Tuning for terminals other than Ghostty or CLIs other than Claude Code and Codex.
- Windows, Linux, mobile, Intel Macs, the App Store and a paid Apple developer account.
- Sharing code with `meeting-copilot`.

## Further Notes

### Prototype results so far

**Insertion in Claude Code 2.1.352 works.** A structured text of 779 characters and 16 lines was sent through Ghostty, and nothing was submitted:

| How it was sent | Result |
|---|---|
| All at once | Collapsed into `[Pasted text #1 +15 lines]` |
| One line at a time, with no delay or 60 ms | Whole and readable |
| Two lines at a time, 60 ms delay | Whole and readable |

The 16 lines took 2.15 s, but the prototype starts one process per line. Called from inside one process, a Ghostty request took 3 to 14 ms, so the same text should take about 0.2 s.

### Still open in task 1

- **Shift+fn:** works, confirmed by the User in daily use.
- **Codex insertion:** not tested. Codex 0.180.0 is waiting for the User's approval in a macOS dialog.

### Risks

| Risk | If it happens |
|---|---|
| macOS reacts to fn alone | Use Right Option |
| Codex collapses text sent in lines | Bring back a review window for Structured |
| Inserting many lines is too slow | Send two or three lines at a time |
| Reloading Whisper delays the first Dictation | Keep it loaded longer |
| The LLM answers instead of rewriting | Stricter prompt, another model, or the Original Text |
| Repository Names do not improve accuracy | Rely on the Personal Dictionary and the Rewriter |
| `/voice` turns out to be good enough | Continue only as a portfolio project |
