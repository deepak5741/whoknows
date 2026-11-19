<p align="center">
  <img src="docs/logo.png" alt="Who Knows logo" width="140" style="border-radius: 24px">
</p>

<h1 align="center">Who Knows</h1>

<p align="center">
  <img alt="Platform" src="https://img.shields.io/badge/platform-macOS%2014.2%2B-black">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-5.9-orange">
  <img alt="Whisper" src="https://img.shields.io/badge/transcription-whisper.cpp-blue">
  <img alt="License" src="https://img.shields.io/badge/license-proprietary-lightgrey">
</p>

A native macOS menu-bar co-pilot for live calls. It listens to **you** and the **other person** on separate audio streams, transcribes both on-device with Whisper, and on demand (⌘K) asks Gemini what you should say next. Answers appear in a floating overlay that is excluded from screen sharing.

> Internal codename: **GhostTeach** (source folder `Sources/GhostTeach`). The built product is **Who Knows**.

---

## Screenshots

| Compact (dark) | Compact (light) |
|---|---|
| ![Compact dark](docs/screenshots/compact-dark.png) | ![Compact light](docs/screenshots/compact-light.png) |

"Hide" folds the panel into a small control bar: ![Hidden](docs/screenshots/compact-hidden.png)

Switch between the **Compact** layout and the **Full** card layout from the header or Settings → Appearance.
Run with `WK_SNAPSHOT=/tmp/wk` to re-render these screenshots.

## Features

- **Dual audio pipelines**
  - **Me** – microphone with Apple voice processing (echo cancellation).
  - **Others** – system / meeting audio via a Core Audio process tap (macOS 14.2+).
- **On-device transcription** with [whisper.cpp](https://github.com/ggerganov/whisper.cpp) (`ggml-base.en`, falls back to `ggml-tiny.en`).
- **Voice activity detection** – audio is cut into utterances after ~0.75 s of silence.
- **AI answers** from Gemini (auto-picks an available Flash model) in a structured format: *Say this*, *Key points*, *Likely follow-up*. Works offline with a small built-in fallback.
- **Floating overlay** – always on top, on all Spaces, collapsible to a pill, adjustable transparency, focus mode.
- **Transcript export** to Markdown on the Desktop.

## How it works

```
Microphone ──► MicStreamCaptureEngine ─┐
                                       ├─► WhisperTranscriptionEngine ─► OverlayViewModel ─► (⌘K) TeachingBrain ─► Overlay panel
System audio ► SystemStreamCaptureEngine┘        (whisper-cli)           (Me / Others text)   (Gemini or offline)
```

| Layer | File | Role |
|---|---|---|
| Entry | `WhoKnowsApp.swift` | Boots `NSApplication` |
| App | `GhostTeachAppDelegate.swift` | Menu-bar item, global hotkeys |
| Audio | `Audio/MicStreamCaptureEngine.swift` | Mic capture + VAD |
| Audio | `Audio/SystemStreamCaptureEngine.swift` | Core Audio process tap + VAD |
| Audio | `Audio/AudioResampler.swift` | Resample to 16 kHz, build WAV |
| Speech | `Transcription/WhisperTranscriptionEngine.swift` | Runs `whisper-cli` per segment |
| AI | `AI/TeachingBrain.swift` | Gemini call, JSON parsing, offline fallback |
| UI | `Overlay/OverlayViewModel.swift` | State, sessions, prompts |
| UI | `Overlay/OverlayWindowController.swift` | Floating `NSPanel` |
| UI | `Overlay/TeachingOverlayView.swift` | SwiftUI overlay |

Legacy, currently unused: `Audio/AudioCaptureEngine.swift`, `Audio/AudioBufferProcessor.swift`, `Transcription/TranscriptionEngine.swift` (Apple Speech).

## Requirements

- macOS **14.2+** on Apple Silicon
- Xcode 15+ / Swift 5.9+
- [Homebrew](https://brew.sh) and whisper.cpp: `brew install whisper-cpp` (provides `/opt/homebrew/bin/whisper-cli`)
- A Gemini API key (optional – offline fallback works without it)

## Setup

```bash
git clone https://github.com/deepak5741/whoknows.git
cd whoknows

# 1. Whisper models (not stored in git)
./scripts/download-models.sh

# 2. Gemini key – either an env var...
export GEMINI_API_KEY="your-key"
# ...or a config file in your home folder
cp config.example.json ~/.ghostteach_config.json   # then edit the key

# 3. Build, package and install to /Applications/Who Knows.app
./scripts/build-app.sh          # add --no-install to only build the .app
```

On first run macOS asks for **Microphone**, **Screen & System Audio Recording** and (for global hotkeys) **Accessibility** permission.

> If the "Them" meter stays flat while others talk, open System Settings → Privacy & Security → Screen & System Audio Recording and allow **Who Knows**. The bundle must ship `NSAudioCaptureUsageDescription` (it's in `Resources/Info.plist`), otherwise macOS hands the tap silent audio.

`run.sh` relaunches an installed copy at `/Applications/Who Knows.app`.

## Shortcuts

| Keys | Action |
|---|---|
| ⌘↵ | Start / stop listening |
| ⌘K | What should I say? |
| ⌘\ or ⌘⇧O | Show / hide overlay |
| ⌘M | Mute / unmute your mic |
| ⌘⇧M | Mute / unmute other person |
| ⌘⇧G | Toggle screen-share visibility |
| Tab+F or ⌥F | Focus mode |
| Tab+H or ⌥H | Hide overlay |
| Tab+S twice or ⌥S twice | Show overlay |

## Project structure

```
.
├── Package.swift
├── Sources/GhostTeach/
│   ├── WhoKnowsApp.swift
│   ├── GhostTeachAppDelegate.swift
│   ├── AI/
│   ├── Audio/
│   ├── Overlay/
│   └── Transcription/
├── Resources/
│   ├── AppIcon.icns, AppIcon.iconset/, AppLogo.png
│   ├── models/            # Whisper models (git-ignored)
│   └── ux_designs/        # UI design exports (small + big layouts)
├── scripts/download-models.sh
└── config.example.json
```

## Known issues / roadmap

- [x] Overlay window is fixed at 700×350; make it resizable to support the small/big layouts in `Resources/ux_designs/`.
- [x] System audio tap is stereo but processed as mono – de-interleave before resampling.
- [x] Keep a per-question history instead of one growing block of text per speaker.
- [ ] Detect questions automatically instead of waiting for ⌘K.
- [x] Pass the structured `AnswerModel` to the UI instead of flattening it to text.
- [ ] Keep one long-running Whisper process instead of spawning `whisper-cli` per segment.
- [ ] Remove hard-coded `/Users/...` and `/opt/homebrew/...` paths.
- [x] Send the Gemini key in the `x-goog-api-key` header instead of the URL.

## License

Private and proprietary. All rights reserved.
