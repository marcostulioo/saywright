<img src="docs/images/logo.svg" width="88" alt="The Saywright logo: a voice bar that lies down into a line of text">

# Saywright

**Type with your voice in any app on macOS.** Hold a key, speak Portuguese mixed with English terms, or just English, and the text appears where your cursor is: an email, a chat, a document, a web page. A second key turns what you say into an organized prompt for Claude Code, Codex or any AI.

Speaking is faster than typing, but raw speech reads badly: it has fillers, corrections and no structure, and "useEffect" comes out as something else. Saywright transcribes on your Mac, cleans up long texts with an open-weight LLM, and types the result where you started talking. For prompts it goes further: it sorts what you said and, in a terminal, spells the names of your project right.

![Demo: an email dictated with Shift + fn comes out clean, then a prompt dictated with Control + fn comes out organized into Problem, Request and Constraints](docs/images/demo.gif)

*A simulation, with the speech sped up. Both final texts are what the LLM returned for these dictations, and the crossed-out words are what it left out.*

> **Status:** early. The core is covered by tests, and the numbers below say what was measured. The LLM passes its 31 evals, about 0.5 s for a cleanup and 0.8 s to organize a long dictation. The choice of speech model with real voice recordings has not been made yet.

## Two keys

| Key | For | Short text | Long text, above 250 characters |
|---|---|---|---|
| **Shift + fn** | Plain speech, anywhere | As you said it | Without fillers and corrections, in paragraphs, in your own tone |
| **Control + fn** | Prompts | As you said it | Organized by what it is: a task, a problem, a question, several requests |

A prompt, said in one breath with three changes of mind:

> cria uma rotina de backup do postgres pra rodar meia noite **aliás duas da manhã** porque meia noite tem o fechamento e guarda no s3 por quinze dias **quer dizer trinta dias** que é o que o jurídico pediu compacta com gzip **na verdade usa zstd** que é mais rápido e se falhar avisa no canal do slack infra alertas

What the LLM made of it, from the [evals](evals/structured.json):

```
Objetivo: criar uma rotina de backup do Postgres.

Requisitos:
- Rodar às 2 da manhã, porque à meia-noite tem o fechamento.
- Guardar no S3 por 30 dias, que é o que o jurídico pediu.
- Compactar com zstd, que é mais rápido.
- Se falhar, avisar no canal do Slack infra-alertas.
```

## What it does

- **Hold to talk, release to insert.** Tap the key to keep recording hands-free, and tap again to stop. To change either key, press the shortcut you want under **Speech Key** or **Prompt Key › Record Shortcut** in the menu: modifiers alone, a combination such as Option + Space, or a function key.
- **Short speech goes in at once, long speech gets help.** Above 250 characters, about 45 words, an LLM cleans it up or, with the prompt key, organizes it: a task gets its goal, context, requirements and constraints; a problem gets its details, what was tried and what is suspected; questions, lists of requests and plain feedback have formats of their own. No detail may be lost. Shorter text needs no LLM and never leaves the Mac, unless you press Tab.
- **The text goes to where you started talking.** Another app may come to the front meanwhile: a Ghostty terminal gets the text behind it, and other apps are brought back first. If that fails, the text is left on the clipboard.
- **It knows your project.** Branch, file and symbol names from the repository open in the focused Ghostty terminal are used to fix what was misheard. A personal dictionary covers the rest.
- **Long prompts stay readable.** Claude Code collapses long pastes into `[Pasted text]`. Saywright sends one line at a time, so you can read and edit the prompt before sending it.
- **It never presses Enter, and never loses what you said.** A terminal running anything else gets one line, because a line break can run a command there. If the LLM is slow or offline, the text goes in as it was heard. The last 7 days are under **History** in the menu, where a click copies a text.
- **Say a name, get a text.** Keep your signature, links and standing instructions as [snippets](#snippets), and say the name to insert one. No LLM is involved.
- **Audio never leaves the Mac** and is never written to disk.
- **Portuguese or English.** Pick one, or automatic, under **Language** in the menu. The text stays in the language you spoke.

The voice indicator, at the bottom of the screen, shows what is going on:

![The voice indicator while recording, locked, in structured mode, processing, inserted and failed](docs/images/voice-indicator.png)

In Ghostty, Saywright knows which program and which project are in front of you. In other apps, browsers included, the text is pasted at once and without project names. Other terminals get one line, unless Claude Code or Codex is all that runs in them. The terminal inside an editor cannot be told from its text, so there a long text may bring line breaks.

| While holding either key | |
|---|---|
| Esc | Cancel. The terminal does not get the key press, so a running agent is not interrupted |
| Tab | Use the LLM for a short text too: first as the other key would, then as this one, then back to normal |
| V, in the first 2 seconds | Insert the last dictation again, or retry it if it could not be transcribed |
| Any other key, in the first 2 seconds | Cancel: it was another shortcut. Later it is ignored, so a slipped finger loses nothing |

## How it works

```mermaid
flowchart LR
    K[Speech key or prompt key] --> R[Record in memory]
    K --> V[Read names from the repository]
    R --> S[whisper.cpp on this Mac]
    V -->|hints| S
    S --> D[Personal dictionary fixes, snippets]
    D --> L[Open-weight LLM, for long texts: clean up or organize]
    V -.->|only from folders you allowed| L
    L --> I[Insert where you started talking]
    D -.->|short text, snippet or LLM failed| I
```

| Part | What is in it |
|---|---|
| `SaywrightCore` | Every rule, with no macOS UI: the dictation engine, modes, vocabulary, history, Whisper and LLM clients |
| `Saywright` | Thin macOS adapters (event tap, microphone, Ghostty, clipboard) and the menu bar app |
| `SaywrightEval` | Runs the real LLM on fixed dictations |

The engine reaches the outside only through small protocols (`Recorder`, `Transcriber`, `Rewriter`, `Target`, `VocabularySource`), which is what makes it testable without a microphone or a network.

## Stack

| Technology | Why |
|---|---|
| **Swift 6, SwiftUI, AppKit** | The key, the microphone, permissions and Ghostty automation are all macOS APIs. The app is under 2 MB |
| **whisper.cpp**, large-v3-turbo q5 | Runs on the GPU and takes hints. It runs in its own process, which leaves memory after 10 idle minutes |
| **Groq** or **OpenRouter**, Qwen 3.8 27B | Open weights and fast, free on Groq up to a daily limit. Chosen by the evals over the larger gpt-oss-120b, which inverted corrections and added things nobody said. Any OpenAI-compatible server on your Mac works too |
| **Ghostty's AppleScript API** | Tells which folder the terminal is in and inserts text without touching the clipboard |
| **Swift Testing** | Works with the Command Line Tools alone, without Xcode |

## Install

You need a Mac with Apple Silicon, macOS 26, [Ghostty](https://ghostty.org) 1.3 or later for the features that depend on the terminal, the Command Line Tools (`xcode-select --install`) and [Homebrew](https://brew.sh).

```sh
brew install whisper.cpp
git clone https://github.com/marcostulioo/saywright.git
cd saywright
scripts/install.sh
```

The script downloads the speech models (about 575 MB), creates a signing certificate for your Mac only, builds the app and opens it from `~/Applications`. The certificate keeps macOS from asking for the permissions again after every build.

macOS then asks for:

| Permission | Why |
|---|---|
| Microphone | To hear you while you record |
| Accessibility | To notice the key, keep Esc from the terminal and paste into other apps |
| Automation, for Ghostty | To insert text and read the terminal's folder |
| Desktop or Documents | Only if your project is there, to read its names |

To have long dictations cleaned up and organized, choose a service under **Cleanup** in the menu:

| Service | Cost | Your text |
|---|---|---|
| [Groq](https://console.groq.com/keys), the default | Free, up to a daily limit and about 3,500 characters at a time. Longer texts go in as they were heard | [Not kept by default](https://console.groq.com/docs/your-data), except to investigate errors or abuse. Turn on Zero Data Retention in its Data Controls to rule that out |
| [OpenRouter](https://openrouter.ai/keys) | Paid per use, far less than a cent per dictation | Every request demands an endpoint with zero data retention |
| A local server, such as Ollama | Free | Never leaves the Mac |

Without a key, Saywright inserts what it heard.

If fn opens the emoji picker, set **System Settings › Keyboard › Press 🌐 key to** to **Do Nothing**, or record another shortcut in the menu.

### Personal dictionary

**Vocabulary › Edit Personal Dictionary** opens a text file with one term per line and how it tends to come out wrong:

```
Vitest: vai teste, vitas
npm run test:watch: npm run test watch
useEffect: use efect
me@example.com: my email
```

### Snippets

**Edit Snippets** in the menu opens a text file. Each name goes in brackets above its text, with other ways to say it after a comma:

```
[minha assinatura, assinatura]
Abraços,
Marcos

[code review]
Review the changes in this branch:
- Look for bugs before style.
- Show the file and line of each finding.
```

Say only the name, with either key, and the text goes in. A sentence that contains the name is left as you said it. To expand a word inside a sentence, such as "my email", use the personal dictionary.

Do not keep passwords there: it is a plain file, and an inserted text stays in the history for 7 days.

## Privacy

| Data | Where it goes |
|---|---|
| Audio | Stays in memory on your Mac, and is dropped after transcription. If that fails, it is kept until you retry it, dictate something else or quit |
| What you said, as text | Only dictations above 250 characters, or when you press Tab: to the one service you chose, Groq, OpenRouter or your local server. Redirects are refused, so a local server cannot pass it on that way |
| Names of files and symbols | Used on your Mac to hear them right, so one that you say is in the text. Others that only sound like it go to the LLM from folders you allowed in the menu. None by default |
| Personal dictionary | Only the terms that you said, or that sound like something you said |
| Snippets | Stay on your Mac |
| File contents | Read on your Mac to find names, and never sent |
| History | A file only you can read, for 7 days |
| API keys | The Keychain |

With OpenRouter, only endpoints with zero data retention are used. It also counts endpoints that keep text for safety review as eligible, unless your account is set to ZDR only. To rule those out, turn on ZDR in your OpenRouter privacy settings.

## Tests

```sh
scripts/test.sh                                   # everything; uses the real Whisper if its model is installed
scripts/eval-rewrite.sh                           # the LLM on fixed dictations; copy .env.example to .env and add a key; about 10 minutes on Groq
docs/demo/render.sh                               # draws the GIF at the top again; needs Node 22, Chrome and gifsicle
```

Tests drive the engine through its public interface with fakes for the microphone, Whisper, the LLM and the clock, and check what the user would notice. The evals check that the LLM adds nothing, loses nothing, and does not answer a dictated question.

## Measurements

On an M5 with 16 GB, with other programs running:

| What | Result |
|---|---|
| Whisper, 6 s of speech | about 1.0 s |
| Whisper, 22 s of speech | about 1.3 s |
| Reading 2,057 names from a repository, while you speak | about 0.2 s |
| One request to Ghostty | 3 to 14 ms |
| Cleaning up a short text on Groq, median of 12 | 0.5 s |
| Organizing a long dictation on Groq, median of 12 | 0.8 s |
| Cleaning up 2,145 characters on Groq | 1.6 s |
| Whisper's memory while loaded | about 730 MB |

## Decisions and learnings

- **Collapsed pastes shaped the insertion.** A 16-line prompt pasted at once became `[Pasted text #1 +15 lines]` in Claude Code. The same text sent line by line stayed whole and readable.
- **The LLM is not trusted.** An answer much longer or shorter than what was said is refused, and the original text goes in instead; when organizing, losing half of the words is already too much. This catches the usual failure of cleanup models, which is answering the dictated question. An answer that was cut off is refused too, or the last requirements would be lost without a sign.
- **The larger model was worse.** gpt-oss-120b passed 14 of the first 22 evals. It writes well, so it completes, summarizes and deduces: "ten, no wait, thirty seconds" became "10 seconds (not 30)". Qwen 3.8 27B keeps to what was said and passes all 31 there are now. It is a preview on Groq, so it may go away; the text then goes in as it was heard, which is better than one with its meaning inverted.
- **Examples weigh more than instructions.** A dictation in English came back in Portuguese, although the prompt asked for the language spoken: every example was in Portuguese. English now has instructions and examples of its own.
- **Two keys instead of a guess.** One key used to look at the app in front to decide between cleaning up and organizing. That was wrong for a prompt in a web page and for a plain remark to an agent. You know which one it is before you speak.
- **Names are matched by sound.** A repository has thousands of names, so only the few that sound like something in the dictation are offered to the LLM. That also keeps the rest private.
- **"Offline" has to be a type, not a check.** An early version sent text to OpenRouter when the local server's address was empty. Now the settings hold one server or the other, and a local one has no way to become remote.
- **The speech server is tied to the app by a pipe.** The kernel closes it when the app ends, even in a crash, so 730 MB are not left in memory.
- **Knowing what runs in the terminal.** Ghostty tells the folder and title of a terminal, but not its program. Saywright looks for `claude` or `codex` in the foreground of a terminal in that folder, and uses the title when two terminals share it. In doubt, it sends one line.
- **What was said must survive.** The text used to go to whatever was in front when it was ready, so an app that appeared at the wrong moment swallowed it. Now the destination is fixed when the key goes down, and a key touched after two seconds of speech no longer cancels it.
- **The microphone opens on its own queue.** The key listener makes every key press on the Mac wait for the app, and a Bluetooth headset can take over a second to open. The indicator appears only when it is recording.
- **No review window.** The CLI prompt is already a place to read and edit.
- **Codex is not checked yet.** Its limit for collapsing pastes comes from its source code.

**Next:** compare Whisper with Parakeet and Qwen3-ASR on real recordings, and measure the whole path from key release to text.

## License

[MIT](LICENSE)
