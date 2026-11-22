<p align="center">
  <img src="docs/logo.png" alt="Who Knows logo" width="120">
</p>

<h1 align="center">Who Knows</h1>

<p align="center">
  <b>A private, on-screen helper for live calls and interviews on macOS.</b><br>
  It listens to you and the other person, writes down what is said, and shows you a clear, human answer when you need one.
</p>

<p align="center">
  <img alt="macOS 14.2+" src="https://img.shields.io/badge/macOS-14.2%2B-111111?logo=apple">
  <img alt="Apple Silicon" src="https://img.shields.io/badge/Apple%20Silicon-M1%E2%80%93M4-111111">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-5.9%2B-F05138?logo=swift&logoColor=white">
  <img alt="whisper.cpp" src="https://img.shields.io/badge/speech-whisper.cpp-2F6FEB">
  <img alt="Gemini" src="https://img.shields.io/badge/AI-Gemini%20%7C%20Claude-8E75FF">
  <img alt="License" src="https://img.shields.io/badge/license-proprietary-lightgrey">
</p>

<p align="center">
  <a href="#-quick-install">Quick install</a> •
  <a href="#-step-by-step-setup">Step-by-step setup</a> •
  <a href="#-using-it-in-a-call">Using it</a> •
  <a href="#%EF%B8%8F-keyboard-shortcuts">Shortcuts</a> •
  <a href="#-troubleshooting">Troubleshooting</a>
</p>

<p align="center">
  <img src="docs/screenshots/compact-dark.png" alt="Who Knows during a call" width="820">
</p>

---

## ✨ What it does

| | |
|---|---|
| 🎙️ **Hears both sides** | Your microphone and the call's sound (Zoom, Meet, Teams, a browser…) are captured separately, so it knows who said what. |
| 📝 **Writes it down on your Mac** | Speech is turned into text **on your Mac** with [whisper.cpp](https://github.com/ggml-org/whisper.cpp). No audio is uploaded. |
| 💬 **Tells you what to say** | Press **⌘K** and it answers the last question in plain, spoken language: *Say this*, *Key points* and the *Likely follow-up*. |
| 🖥️ **Reads your screen** | Press **⌃⌥R** when someone shows code, a diagram or an error. Or jump straight to **Find bug**, **Review**, **Optimize** or **Explain**. |
| 📋 **Uses what you copy** | Copy a question or code during the call and press **⌃⌥V**. |
| 📄 **Knows your background** | Add your resume, the job description or notes at the start, so answers fit you and the role. |
| 🙈 **Stays private** | The overlay is hidden from screen sharing and screenshots. Nothing happens unless you press a key. |

---

## 📸 Screenshots

| First screen: add your resume and notes | Read screen: find the bug |
|---|---|
| ![Session setup](docs/screenshots/session-setup.png) | ![Screen reading](docs/screenshots/screen-reading.png) |

| Full layout | Settings |
|---|---|
| ![Full layout](docs/screenshots/full-layout.png) | ![Settings](docs/screenshots/settings.png) |

| Code answers | Light theme |
|---|---|
| ![Code](docs/screenshots/compact-code.png) | ![Light](docs/screenshots/compact-light.png) |

---

## ✅ Requirements

| Need | Version | Why |
|---|---|---|
| **Mac with Apple Silicon** (M1, M2, M3, M4) | – | Whisper runs on the Mac's GPU |
| **macOS** | **14.2 Sonoma** or newer (tested on macOS 26 Tahoe) | Capturing the call's sound needs 14.2+ |
| **Apple Command Line Tools** | any recent | Builds the app (full Xcode is **not** needed) |
| **Homebrew** | any | Installs whisper.cpp |
| **whisper.cpp** | 1.9+ (tested 1.9.5) | Speech-to-text engine (`whisper-server`, `whisper-cli`) |
| **Disk space** | ~1 GB | ~800 MB of Whisper models + the app |
| **Gemini API key** | free | Writes the answers. [Get one here](https://aistudio.google.com/apikey) |
| **Claude API key** | optional, paid | Use Claude instead of, or together with, Gemini. [Get one here](https://console.anthropic.com/) (billed per use) |
| **Internet** | – | Only for the AI answers. Speech-to-text works offline. |

---

## 🚀 Quick install

Already have Homebrew? Paste these one by one into **Terminal**:

```bash
xcode-select --install
```

```bash
brew install whisper.cpp
```

```bash
git clone https://github.com/deepak5741/whoknows.git ~/whoknows && cd ~/whoknows
```

```bash
./scripts/download-models.sh
```

```bash
./scripts/build-app.sh
```

```bash
open "/Applications/Who Knows.app"
```

Then add your key in the app (**Settings → AI provider**) and allow the permissions macOS asks for. Details for every step are below.

---

## 🧭 Step-by-step setup

### Step 1 — Install Apple's Command Line Tools

These give you `git`, `swift` and the macOS SDK.

```bash
xcode-select --install
```

A window opens; click **Install**. Already installed? It says so, and you can move on.

Check:

```bash
swift --version
```

### Step 2 — Install Homebrew

Skip this if `brew --version` already works.

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

When it finishes, run the two `echo … >> ~/.zprofile` lines it prints, then open a new Terminal window.

### Step 3 — Install whisper.cpp (speech-to-text)

```bash
brew install whisper.cpp
```

> The Homebrew package used to be called `whisper-cpp`. Both names install the same thing.

Check that both programs exist:

```bash
ls /opt/homebrew/bin/whisper-server /opt/homebrew/bin/whisper-cli
```

### Step 4 — Get the code

```bash
git clone https://github.com/deepak5741/whoknows.git ~/whoknows
```

```bash
cd ~/whoknows
```

You can clone it anywhere; `~/whoknows` is just an example.

### Step 5 — Download the Whisper models

```bash
./scripts/download-models.sh
```

This downloads three models (about 800 MB) into `Resources/models/`. It also links them into `~/Library/Application Support/WhoKnows/models/`, where the app reads them. Linking takes no extra disk space.

| Model | Size | Used for | Direct download |
|---|---|---|---|
| `ggml-base.en.bin` | 148 MB | Fast live words while people talk | [download](https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en.bin) |
| `ggml-large-v3-turbo-q5_0.bin` | 574 MB | Accurate final text: tech terms, quiet or accented speech | [download](https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin) |
| `ggml-tiny.en.bin` | 78 MB | Backup if `base.en` is missing | [download](https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-tiny.en.bin) |

All models come from [huggingface.co/ggerganov/whisper.cpp](https://huggingface.co/ggerganov/whisper.cpp).

<details>
<summary><b>Downloading by hand instead</b></summary>

```bash
mkdir -p ~/Library/Application\ Support/WhoKnows/models
```

```bash
cd ~/Library/Application\ Support/WhoKnows/models
```

```bash
curl -L -O https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en.bin
```

```bash
curl -L -O https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin
```

```bash
curl -L -O https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-tiny.en.bin
```

</details>

### Step 6 — Build and install the app

```bash
./scripts/build-app.sh
```

This builds the app in release mode, signs it on your Mac, and installs it as **`/Applications/Who Knows.app`**. The first build takes 1–2 minutes.

To only build it without installing (output: `.build/app/Who Knows.app`):

```bash
./scripts/build-app.sh --no-install
```

### Step 7 — Add your API key (Gemini, Claude, or both)

1. Get a free key at **[aistudio.google.com/apikey](https://aistudio.google.com/apikey)** → **Create API key** → copy it.
2. Open the app:
   ```bash
   open "/Applications/Who Knows.app"
   ```
3. Click the **⚙︎ Settings** (sliders) icon → **Gemini API key** → **Paste from clipboard** → **Save**.
   It shows **Saved and verified** when the key works.
4. *(Optional)* Add a **Claude API key** the same way. Create it at **[console.anthropic.com](https://console.anthropic.com/)** (needs prepaid credits).
5. Pick the AI under **Settings → AI provider**:

| Choice | What happens |
|---|---|
| **Gemini** | Every answer comes from Gemini. |
| **Claude** | Every answer comes from Claude. Choose the model: Sonnet 5.5 (default), Opus 5.5 or Haiku 5.5. |

Gemini also has a model picker: **Automatic (fastest)** races the models and keeps whichever answers first (models that hang are moved to the back), or pick one model yourself. The free Gemini tier is sometimes overloaded, so answers can be slow at busy times; a Claude key with credits in **Auto** mode avoids that.
| **Auto** | Each question goes to **both** at once. The first good answer is used. With only one key it uses that one. |

If the chosen AI has no key but the other one does, the app uses the other one.

<details>
<summary><b>Other ways to set the key</b></summary>

As a config file in your home folder:

```bash
cp config.example.json ~/.ghostteach_config.json
```

```bash
open -e ~/.ghostteach_config.json
```

Replace `YOUR_GEMINI_API_KEY` (and `YOUR_CLAUDE_API_KEY`, if you use Claude) with your keys and save.

Or as an environment variable (useful for development runs):

```bash
export GEMINI_API_KEY="your-key-here"
export ANTHROPIC_API_KEY="your-claude-key-here"   # optional
```

</details>

### Step 8 — Allow the macOS permissions

macOS asks the first time each feature is used. Allow them **before** your first call, so no prompt can show up on a shared screen.

Open **System Settings → Privacy & Security**:

| Permission | Where in Privacy & Security | What it's for |
|---|---|---|
| **Microphone** | Microphone | Hearing **you** |
| **System Audio Recording** | Screen & System Audio Recording → *System Audio Recording Only* | Hearing the **other person** |
| **Screen Recording** | Screen & System Audio Recording → *Screen & System Audio Recording* | **Read screen** (⌃⌥R) |
| **Accessibility** | Accessibility | Keyboard shortcuts that work while another app is in front |

After switching a permission on, **quit and reopen** Who Knows; macOS only applies it after a restart.

Opens the right Settings page directly:

```bash
open "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
```

Who Knows not in a list? Click **+** under that list and pick **Applications → Who Knows**.

### Step 9 — Check that it works

1. Open Who Knows. The first screen asks **"What's this call about?"**. Add your resume or notes, or click **Skip for now**.
2. Press **⌘↵** to start listening. Speak; your words appear under **You**.
3. Play any video with speech; it appears under **Them**.
4. Press **⌘K**. An answer appears in a few seconds.

You're set. 🎉

---

## 🎧 Using it in a call

1. **Before the call:** open Who Knows, add your resume / job description / notes, and click **Start session**.
2. **Join the call** in Zoom, Meet, Teams or a browser as usual.
3. Press **⌘↵** to start listening.
4. When they ask something, press **⌘K** and read the **Say this** line in your own words.
5. Need a different take? **⌘1** shorter · **⌘2** with an example · **⌘3** go deeper · **⌘4** show code.
6. **They share code or a diagram?** Move the mouse over that screen and press:
   - **⌃⌥R** to answer whatever they asked about it
   - **⌃⌥B** find the bug · **⌃⌥C** review · **⌃⌥O** optimize · **⌃⌥E** explain
7. **They paste something in chat?** Copy it and press **⌃⌥V**.
8. **After the call:** click **End** (⏻). Answers and transcript are cleared, and you're back on the first screen. Your files stay listed there for next time; click **Clear all** to remove them.

### How "Read screen" works

- Each press takes **one silent screenshot** of the screen under your mouse. Who Knows itself is left out of it.
- Screenshots taken within **5 seconds** of each other are grouped. Each new one restarts the 5-second timer, like a debounce. When the timer runs out, they go to the AI **together as one context**; for example, the top and bottom of a long file.
- While it waits you'll see *"2 screenshots · Find bug · answering in 3s"*, with **Send now** and **Discard**.
- After the answer, the group is cleared. The next screenshot starts fresh.
- No sound, no flash, no focus change, and the mouse doesn't move. macOS may show its own small screen-recording icon in **your** menu bar; others only see it if you share your whole screen.

### Making it look right

- **Resize:** drag any corner of the panel. The size is remembered.
- **Move:** drag the panel's background.
- **Layouts:** *Compact* (control bar + panel) or *Full* (with question history). Settings → Appearance.
- **Theme and transparency:** Settings → Appearance.
- **Earlier questions:** the left list (full layout) scrolls and follows the selected answer. Use ▲ ▼ next to the count, or ⌘[ / ⌘], and the ⤒ ⤓ buttons jump to the newest / oldest question.
- **Transparency:** Settings → Appearance → *Background transparency* goes up to 100%. Above about 60% the blur is off, so the screen behind (for example your code) can be read through the window.
- **Transcript:** hidden by default. It still listens, and ⌘K answers work the same. To see the You / Them text, turn on Settings → Appearance → *Show live transcript*.
- **Answer automatically:** Settings → Answers → *Answer automatically when asked a question*. When the other person finishes a question (a "?" or a question/request like "tell me about…", "how does…"), the app waits, and if they say nothing more it writes the answer for you. Set the wait with the slider (0 to 5 seconds, default 3). It works like a debounce: when they pause (about 1 s) the countdown appears; if they start talking again it resets and starts over once they stop. Every new question is answered, even if it repeats an earlier one. A small "answering in Ns" bar shows the countdown, with **Answer now** and **Cancel**. While anyone is speaking, a moving wave and "Hearing them… / Hearing you…" show on screen, even with the transcript hidden. Each question is answered once. Your own voice is ignored unless you turn on *Also answer when I ask*, which lets you test by speaking into your mic.
- **Tech words:** Settings → *Your tech terms*. Add names it should always spell right (e.g. `Pinia, Nuxt, Razorpay`).

---

## ⌨️ Keyboard shortcuts

Every shortcut can be changed, or removed, in **Settings → Keyboard shortcuts**.

| Shortcut | Action |
|---|---|
| **⌘↵** | Start / stop listening |
| **⌘K** | What should I say? |
| **⌘M** | Mute / unmute my mic |
| **⌘⇧M** | Mute / unmute the other person |
| **⌃⌥R** | Read my screen |
| **⌃⌥B** | Screenshot → find the bug |
| **⌃⌥C** | Screenshot → review the code |
| **⌃⌥O** | Screenshot → optimize the code |
| **⌃⌥E** | Screenshot → explain the code |
| **⌃⌥V** | Answer about what I copied |
| **⌘1** / **⌘2** / **⌘3** / **⌘4** | Shorter / With an example / Go deeper / Show code |
| **⌘[** / **⌘]** | Previous / next answer |
| **⌃⌥↑ ↓ ← →** | Scroll the answer (← → scrolls wide code) |
| **⌘\\** | Show / hide the overlay |
| **⌥F** | Focus mode (solid background) |
| **⌘⇧G** | Let others see the overlay in screen share (off by default) |

Shortcuts with no default key (set your own): Follow-up, Recap, Copy answer, Collapse answers, Switch layout, Session context, End session.

---

## 🔄 Updating

```bash
cd ~/whoknows
```

```bash
git pull
```

```bash
./scripts/build-app.sh
```

Your settings, shortcuts and permissions are kept across updates.

---

## 🛠 Troubleshooting

<details>
<summary><b>"Screen reading is off" even though the switch is ON</b></summary>

The switch was saved for an older build of the app. Turning it off and on keeps the old record.

1. In Who Knows: **Settings → Screen & clipboard → Fix permission**.
2. Switch **Who Knows** on. If it isn't in the list, click **+** and pick it from Applications.
3. Click **Reopen Who Knows**.

Or reset it from Terminal (this only affects Who Knows), then repeat steps 2–3:

```bash
tccutil reset ScreenCapture com.deepakrawat.WhoKnows
```

</details>

<details>
<summary><b>Nothing appears under "You" or "Them"</b></summary>

Check the models are where the app reads them:

```bash
ls -lh ~/Library/Application\ Support/WhoKnows/models
```

If the folder is empty, run `./scripts/download-models.sh` again from the repo folder.

Check whisper.cpp is installed:

```bash
which whisper-server whisper-cli
```

</details>

<details>
<summary><b>"Them" stays flat while the other person talks</b></summary>

Allow **Who Knows** under **Privacy & Security → Screen & System Audio Recording → System Audio Recording Only**, then quit and reopen the app.

</details>

<details>
<summary><b>Shortcuts don't work while another app is in front</b></summary>

Allow **Who Knows** under **Privacy & Security → Accessibility**, then quit and reopen the app.

</details>

<details>
<summary><b>Answers don't appear, or say there's no key</b></summary>

Open **Settings → AI provider** and check each key says **Key set** and **Saved and verified**. If not, create a new key ([Gemini](https://aistudio.google.com/apikey), [Claude](https://console.anthropic.com/)) and paste it again. A Claude error such as "no credits left" means the Anthropic account needs credits.

</details>

<details>
<summary><b>The overlay disappeared</b></summary>

Press **⌘\\**, or click the Who Knows icon in the menu bar → **Show / hide overlay**.

</details>

<details>
<summary><b>Start over with a fresh copy of the app</b></summary>

```bash
pkill -x WhoKnows
```

```bash
./scripts/build-app.sh
```

```bash
open "/Applications/Who Knows.app"
```

</details>

---

## 🔒 Privacy

- **Audio never leaves your Mac.** Speech-to-text runs locally with whisper.cpp.
- **Only when you ask**, the question, recent transcript, your session notes and any screenshot or copied text are sent to the AI you chose (Google's Gemini API, Anthropic's Claude API, or both in Auto mode) to write the answer.
- **Screen and clipboard are only read when you press their shortcut.** The clipboard is only read for things you copied after the session started, and never for Who Knows' own copies.
- **Session context** (resume, notes) is stored only on your Mac (`~/Library/Application Support/WhoKnows/`) until you click **Clear all** on the first screen.
- The overlay is **excluded from screen sharing and screenshots** (unless you turn on ⌘⇧G).

---

## 🗑 Uninstall

```bash
pkill -x WhoKnows
```

```bash
rm -rf "/Applications/Who Knows.app"
```

```bash
rm -rf ~/Library/Application\ Support/WhoKnows
```

```bash
rm -f ~/.ghostteach_config.json ~/Library/Preferences/com.deepakrawat.WhoKnows.plist ~/Library/Preferences/WhoKnows.plist
```

```bash
tccutil reset All com.deepakrawat.WhoKnows
```

Optional, to remove the speech engine too:

```bash
brew uninstall whisper.cpp
```

---

## 👩‍💻 For developers

<details>
<summary><b>Run from source, tests and screenshots</b></summary>

Build and run without installing:

```bash
swift build
```

```bash
.build/debug/WhoKnows
```

Built-in self-tests (they print `PASS` / `FAIL`):

| Command | What it checks |
|---|---|
| `.build/debug/WhoKnows --selftest` | Audio and transcription pipeline |
| `.build/debug/WhoKnows --shortcut-test` | Default shortcuts, conflicts, saving |
| `.build/debug/WhoKnows --clipboard-test` | Only copies made during the session are read |
| `.build/debug/WhoKnows --debounce-test` | Screenshots within 5 s are sent together, then cleared |
| `.build/debug/WhoKnows --autoanswer-test` | Auto-answer waits for quiet, restarts on new words, can be cancelled (about 10 s) |
| `.build/debug/WhoKnows --screen-test out.jpg` | Takes one screenshot |
| `.build/debug/WhoKnows --image-ask screen-bug "" a.png b.png` | Sends images to the AI as Find bug (also `screen-review`, `screen-optimize`, `screen-explain`, `screen`) |
| `.build/debug/WhoKnows --ask "question"` | One answer from the selected AI |
| `.build/debug/WhoKnows --context-ask "question" resume.pdf` | Answer using an uploaded file |
| `.build/debug/WhoKnows --fix-terms "text"` | Tech-term spelling fixes |

Check screen permission from the **installed** app (macOS judges the app, not Terminal):

```bash
open -n --stdout /tmp/wk-probe.txt "/Applications/Who Knows.app" --args --screen-probe; sleep 6; cat /tmp/wk-probe.txt
```

Re-render the README screenshots:

```bash
WK_SNAPSHOT=/tmp/wk .build/debug/WhoKnows
```

</details>

<details>
<summary><b>How it works</b></summary>

```
Microphone ───► MicStreamCaptureEngine ────┐
                                           ├─► WhisperTranscriptionEngine ─► OverlayViewModel ─► TeachingBrain ─► Overlay
Call audio ───► SystemStreamCaptureEngine ─┘     whisper-server :8178 (base.en, live)            (Gemini, JSON
                                                  whisper-server :8179 (large-v3-turbo, final)     answer + code)
Screen ───────► ScreenReader (ScreenCaptureKit, 5 s batch) ──────────────────────┘
Clipboard ────► ClipboardWatcher (session-only) ─────────────────────────────────┘
Resume/notes ─► SessionContext (PDF, Word, Excel, PowerPoint, images via OCR) ───┘
```

| Area | File |
|---|---|
| App start, menu bar, shortcuts | `WhoKnowsApp.swift`, `GhostTeachAppDelegate.swift`, `Shortcuts.swift` |
| Audio capture | `Audio/MicStreamCaptureEngine.swift`, `Audio/SystemStreamCaptureEngine.swift` |
| Speech-to-text | `Transcription/WhisperTranscriptionEngine.swift` |
| AI answers | `AI/TeachingBrain.swift` |
| Resume / notes | `AI/SessionContext.swift` |
| Screen and clipboard | `AI/ScreenAndClipboard.swift` |
| Overlay window and UI | `Overlay/` |
| Build and models | `scripts/build-app.sh`, `scripts/download-models.sh` |

</details>

<details>
<summary><b>Project layout</b></summary>

```
.
├── Package.swift
├── Sources/GhostTeach/        # app source (internal codename: GhostTeach)
│   ├── AI/                    # Gemini + Claude, session context, screen + clipboard
│   ├── Audio/                 # mic + call audio capture
│   ├── Overlay/               # SwiftUI overlay, settings, setup screen
│   └── Transcription/         # whisper.cpp servers
├── Resources/                 # Info.plist, app icon, models/ (git-ignored)
├── scripts/                   # build-app.sh, download-models.sh
├── docs/                      # logo + screenshots
└── config.example.json        # API key template
```

</details>

---

## 📄 License

Private and proprietary. All rights reserved.
