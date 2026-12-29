# HartBeat OS Knowledge Harvester

<a href="https://hartbeatos.com/"><img src="Resources/HartBeatOS-Header.png" alt="HartBeat OS — Your Business AI Operating System" width="360"></a>

**Go Beyond Prompting. Feed Your AI with Harvested Knowledge. Create Better Anything.**

**Human Era: Good Input = Good Output.**

**Age of Human and AI: Better Knowledge Input = Exponential Output. Empowering you to Create Better Anything.**

This is our guiding philosophy, not a measured performance multiplier or a guarantee of AI outcomes.

Harvest. Extract. Organize Knowledge. Empower Your AI.

A free knowledge-capture tool for developers, researchers, content creators and AI builders. Turn authorized videos, audio, screenshots and visual material into organized, reusable knowledge for your AI workflows. An indispensable tool to harvest, extract and organize knowledge — empowering you and your AI to create better anything.

**Stable release: v1.8.4 · build 10909 · Apple Silicon · source edition**

For developers and technical users, use the [source release](https://github.com/HartBeat-OS/knowledge-harvester/releases/tag/v1.8.4) and [setup guide](INSTALL_MAC.md). A compiled build for future signing is prepared separately through native CI; a Developer ID-signed and notarized consumer download is not yet available. All application features remain free.

**What’s new in v1.8.4:** The header disclosure chevron switches between the original expanded branding and a compact row with the HartBeat OS logo, larger bold Knowledge Harvester name beside it, and a small right-aligned two-line version/build caption from the installed bundle. The full header opens expanded on every new main-window session; collapse/expand is remembered only within that session, including across mode changes. The prior saved header choice is ignored. Batch Mode, Change Mode, Settings and the pinned footer remain accessible. The header choice integrates with optional automatic height fitting.  Dynamic fitting measures the full uncompressed main body, actual viewport and fixed footer, reserving native window chrome and insets; all collapsed panels, including Love this FREE App?, are intended to fit without scroll when the display allows. One bounded post-fit check corrects any remaining under-fit.  Instructions and About remain in a fixed, fully visible footer beneath the scrolling content in both sizing modes. Automatic height fitting includes the measured footer height and caps only the available content viewport against the display.  Settings → Appearance includes **Automatically Resize Window to Fit Content**, checked by default and remembered. The main window adjusts height on mode and section changes, keeps its width and top edge when possible, and fits within the display; uncheck to retain the user-selected size. Manual resizing and vertical scrolling remain available in both states. Automatic fits pause during active processing, recording and settings/model windows.  URL Video shares the exact same bright lime idle fill and deeper hover fill in Change Mode and the harvesting action, with matching lime panel tints/borders. Clicking the idle action with a missing or invalid HTTPS URL expands Step 2 and focuses the Video URL field without starting harvesting. A valid URL proceeds through the existing validated download workflow; the action is disabled during processing. Other mode colors and green Creator Library are unchanged. Global Change Mode is between Batch Mode and Settings in the header; its six colored choices expand beneath the header controls, then collapse on selection without running a job. Selecting a single-item mode from idle Batch Mode returns to Single Mode. Each mode has a full-width action and its contextual How It Works link; active and paused jobs keep the selector disabled. Fresh Frame Harvester settings prioritize broader visual coverage: Hybrid, Detailed, OCR on, five-second interval, JPEG, generate transcript if missing, knowledge ZIP and open destination enabled. Existing saved preferences are preserved. Manual harvesting offers an unchecked per-run “Copy original source video into the destination folder” option; verified copies live in Source Video outside the knowledge ZIP. The main window can be resized horizontally and vertically using native macOS window controls; vertical scrolling and the pinned processing panel remain available. A compact default size and readable minimum replace the old fixed width and content-driven height cap. Both URL Video and Screen Capture use the identical checkbox label “Automatically Run Step 3 Harvesting Frames from Video”; Batch Mode retains its separate per-video label. The optional Pay it forward panel explains the FREE-app philosophy, potentially thousands of dollars in productivity value, and the founder’s 11% contribution commitment to Ehsan’s Unity & Peace Mission once payments are enabled. Suggested amounts remain informational only; all features remain free. Local Media groups its transcript-only action, idle instruction and How It Works controls in a fixed blue-bordered Step 2 panel. System Audio uses an orange-bordered Step 2 panel with a matching idle instruction; Stop remains available while recording. Screen Shot uses a pink-bordered Step 2 panel grouping its idle instruction, capture action and How It Works. Screen Capture groups its action and automatic Step 3 checkbox inside a fixed red-bordered Step 2 panel, with one instruction above the button when idle; the instruction hides while recording or busy. URL Video groups its action and checkbox in a matching lime-green-bordered action panel below the URL setup. One concise instruction above the URL Video button guides harvesting; redundant URL-form guidance and generic idle download text are removed. Clearly clipped trailing hashtags are excluded; a new feed package can repair corroborated clipped tags from older sidecars without editing existing files. One local Whisper run now produces both Markdown and timed SRT transcripts; Step 3 reuses existing library text/cues without another recognition pass. The main interface displays the installed build number. Step 3 is hidden for URL Video and Screen Capture until the automatic option is checked; direct Local Video dynamically displays the purple Frame Harvester as Step 2, with a matching destination-folder checkbox; video-output Batch Mode retains Step 3. The screenshot clipboard offers independent, mutually exclusive original and transparent PNG choices; the live progress display reports measured feedback without an estimated human-time-saved value. The Whisper Model Manager is now a separate movable, resizable window with vertically scrolling content, a pinned action/Close area and display-change fitting. New output uses human-readable names with Finder-style numbered collisions, retains source IDs as provenance, and includes original MP3/AIFF speech samples for [Test Your Installation](INSTALL_MAC.md#test-your-installation). The Whisper Model Manager now keeps optional automatic discovery and existing-file selection under collapsed Advanced Options; successful Verify & Use Model returns to Settings, and Close dismisses without applying an unconfirmed selection. Colored section headers (including Batch Mode) and all six action buttons now transition their own color on hover, preserving the existing color coding and label contrast. Lime URL Video and orange Podcast/Radio/System Audio now use more pronounced, deeper hover shades with black labels; their normal colors and the other four action hover states remain unchanged. No new outlines or movement. Settings, Change Mode, Instructions, About, Choose…, Paste/Clear and the platform selector now transition the button fill to gold on hover, with no separate highlight box. This branch adds the shared gold hover highlight to the main HartBeat OS logo and makes the application name a direct link to the public GitHub repository. The logo continues to open HartBeatOS.com. The candidate is for testing, not a new stable release.

[What's new in v1.8.3](docs/releases/v1.8.3.md): a clearer, action-specific workflow with six contextual How It Works guides; the Intelligent Video Frame Harvester with optional automatic Step 3, local video harvesting and remembered Finder opening; the knowledge-only AI Knowledge Feed Package ZIP; measured processing progress and estimated human time saved; improved header controls and a distinct origin story for the FREE app and the broader HartBeat OS Business AI Appliance.

New in v1.8.2: share the FREE app with an editable invitation, greeting, Apple Silicon compatibility note and visible public GitHub link. One Copy Message button copies exactly the displayed text; no automatic send or clipboard change until requested. See the [release notes](docs/releases/v1.8.2.md).

[Download / releases](https://github.com/HartBeat-OS/knowledge-harvester/releases/latest) · [Setup & installation](INSTALL_MAC.md) · [Instructions](USER_GUIDE.md) · [About](ABOUT.md) · [Contribute](CONTRIBUTING.md)

## Your knowledge-harvesting multitool

<img align="right" src="Resources/HartBeatOS-KnowledgeMultitool.png" width="108" alt="HartBeat OS red, gold and silver multitool illustration">

| Tool | What it does |
|---|---|
| URL Video + Audio + Transcript | Extract supported authorized media, available captions and local speech transcripts. |
| Screen Capture + Audio + Transcript | Record a display, selected region or window with optional cursor and microphone. A pulsing red recording dot and elapsed timer confirm recording has started. |
| Local Media — Generate Transcript Only | Transcribe an existing audio/video file without replacing the original. |
| Podcast/Radio/System Audio Capture + Transcript | Record supported system playback without video or microphone; optionally transcribe it. |
| Screen Shot | Save PNG, JPG or transparent PNG; opt in to original or transparent PNG clipboard copying and/or opening the saved folder. |
| Creator Library (Batch Mode) | Preview and process selected creator videos or local media; retain source metadata, indexes and progress. |
| Local Video — Intelligent Frame Harvester | Select existing videos; generate numbered snapshots and an optional AI Knowledge Feed Package ZIP. Step 3 appears for URL Video and Screen Capture only when automatic frame harvesting is enabled; direct Local Video opens the purple Frame Harvester as Step 2. |

### What makes Knowledge Harvester useful

- **Local intelligent background removal:** Logos, Graphics & Illustrations (default) and Photos, People & Objects. No paid service, image upload or additional model download. Results are heuristic: an unsuitable mode or image may produce no transparent PNG, and complex edges can require manual cleanup. Try the other mode or a tighter crop; preserve an original PNG/JPG and use a dedicated editor for precise results. Consider privacy before using an online editor.
- **Creator Library:** Experimental authorized YouTube channel/playlist and TikTok creator-profile discovery (up to 100 inspected entries); local folder transcription; preview, select, pause and resume via verified completed outputs. Other platforms are not supported for batch. Source descriptions/hashtags are retained where available.
- **Intelligent Video Frame Harvester:** Choose Intelligent, Fixed Interval or Hybrid for up to 20 existing local videos, optional Apple Vision OCR and local timestamped Whisper transcription. The knowledge-only ZIP contains available Markdown, hashtags/source URL text and numbered JPEGs, not raw MP4/MP3, JSON or SRT. Heuristic detection can miss short/subtle changes; up to 4 hours and 2,000 snapshots per video.
- **Organized output:** One fixed child library inside your chosen Destination Parent Folder. New captures and downloads use readable, source-aware folders. Existing media and older library folders are not migrated, renamed or deleted.
- **Native controls:** Resizable and vertically scrollable main window with optional automatic height fitting, full-width sections, optional screenshot clipboard copy, local Whisper Transcription Model Manager in Settings, illustrated instructions, independent resizable help windows, full-size invitation artwork and voluntary feedback. The offline How It Works window explains visual frame extraction, and a pinned processing panel shows live elapsed time and estimates only from measured stage progress.

### Go Beyond Prompting: Feed Your AI with Visual Knowledge

![How Knowledge Harvester works: local-first processing of authorized media, available transcripts, selected visual frames and source details, optional video knowledge package, and user-selected compatible AI inputs.](docs/images/knowledge-harvester-how-it-works.svg)

[How Knowledge Harvester works — the complete workflow](docs/HOW_KNOWLEDGE_HARVESTER_WORKS.md)

Many AI systems cannot accept video directly, and even video-capable models can have duration, context, file-size and token limits. Use your local computer to prepare a reusable visual knowledge package locally without using provider tokens for frame extraction, OCR or local Whisper transcription. Supply your prompt, the relevant timestamped transcript when speech is available, and the selected images to a compatible multimodal AI. Silent reels and slide-only videos can be useful even without a transcript. The optional AI Knowledge Feed Package ZIP (AI-Knowledge-Feed-Package.zip) bundles every saved frame as a timestamped JPEG, available transcripts and source information, and a Markdown index in one archive per video. Upload it if your AI accepts ZIP files, or unzip it and choose the inputs your AI supports. External AI analysis can still consume provider tokens or incur fees. Improved output and token savings are not guaranteed; verify the extracted material against the original.

## Build and install

Apple Silicon Mac required. Intel Mac, Windows and Ubuntu ports are deferred while we focus on quality and reliability on the existing platform. No mobile version is available. macOS 15+ is recommended for all features; some non-capture workflows support macOS 13+, system audio capture requires macOS 14.2+. Install Xcode Command Line Tools and the optional media/transcription tools that you need, following [Setup & Installation](INSTALL_MAC.md). Local Whisper requires a compatible CLI and model; screenshots do not require those tools.

Quit previous app copies. Use a fresh checkout of the public stable tag v1.8.4:

```bash
git clone --branch v1.8.4 --single-branch \
  https://github.com/HartBeat-OS/knowledge-harvester.git
cd knowledge-harvester
bash build-mac.sh && bash install-mac.sh --install
```

The build runs automated tests and verifies the locally ad-hoc-signed application. The installer backs up supported old copies and installs the canonical app in /Applications. No dependencies are silently installed; no Developer ID-signed or notarized binary is distributed. Do not use sudo or disable macOS security. Review the scripts before running them. Approve only the requested macOS permissions when needed.

## Harvest, extract and organize

1. Set the **Destination Parent Folder** (default Downloads).
2. Pick one of the six single-item actions or enable **Batch Mode**. Start explicitly.
3. Inspect the results inside `HartBeat_OS_Knowledge_Harvester_Library`.
4. For existing videos, generate an optional **AI Knowledge Feed Package** to feed your preferred AI, with source provenance and reviewed transcripts.
5. Open **Instructions** for illustrated workflows, or [read the complete guide](USER_GUIDE.md).

Example creator-library output (files depend on source, selected outputs and successful processing):

```text
HartBeat_OS_Knowledge_Harvester_Library/
├── YouTube/
│   └── Creator Name/
│       └── Video Title/
│           ├── video.mp4
│           ├── audio.mp3
│           ├── transcript.md
│           ├── transcript-timestamped.srt
│           ├── description.txt
│           ├── hashtags.txt
│           ├── source-url.txt
│           └── AI Knowledge Package/
│               └── AI-Knowledge-Feed-Package.zip
├── Screen Capture/
├── Audio Captures/
├── Screen Shots/
├── Local Media/
└── Intelligent Video Frame Harvester/
```

Manual local transcript and frame jobs always use their dedicated sections in the selected library; automatic frame packages stay beside acquired media. Existing outputs are untouched. An explicitly requested original-video copy is byte-verified and stored under Source Video in the new local frame package; never included in ZIP or automatic acquisition. Optional source attribution is local metadata, not a download. The app is local-first, not internet-free: download URLs, optional upstream tools/models, release checks and links may use the network. No cloud transcription or paid image-removal API is required. Use authorized media, respect access controls and privacy, and verify machine-generated outputs.

## Your Invitation to Build a Better AI Future

**Envisioned by One. Built by Many. Used by All.**

[![HartBeat OS CrowdBuild — a community building a better AI future](Resources/HartBeatOS-CrowdBuild-Invitation.jpg)](docs/HARTBEAT-OS.md)

Discover HartBeat OS — the Swiss Army Knife for Business AI. Imagine saying “Hey Genie, I need 50 new qualified leads for my sales team by tomorrow.” In the wider HartBeat OS vision, **AI Genie** is your concierge, **AI Maestro** plans and orchestrates the mission, and **Skilled AI Beats** — your skilled AI doers army — bring it to life. **Mission: Possible.**

This is an invitation to help build the envisioned AI workforce, not a claim that Genie, Maestro or Beats are implemented in Knowledge Harvester.

[Explore the illustrated invitation](docs/HARTBEAT-OS.md) · [Explore HartBeat OS — for businesses](https://hartbeatos.com/) · [Explore CrowdBuild — for developers](https://hartbeatos.com/crowdbuild/)

[Architected by Richard Hart — Architect 0000 · HartBeat OS, Inc.](https://hartbeatos.com/about/)

## Share feedback and contribute

- [Star this repository](https://github.com/HartBeat-OS/knowledge-harvester) if you wish to support or bookmark the project.
- [Report a bug or suggest a feature](https://github.com/HartBeat-OS/knowledge-harvester/issues). Include the version/build, macOS version, hardware and reproducible steps; remove private data.
- [Contributing guide](CONTRIBUTING.md): development, tests, scope and how to propose changes. [CrowdBuild](https://hartbeatos.com/crowdbuild/) is the broader HartBeat OS developer initiative.
- Choose Share Feedback in the app for GitHub or Trustpilot. The Trustpilot link is a temporary homepage until a verified profile is linked; no rating or review is collected by the app.

## Documentation and licenses

[Instructions](USER_GUIDE.md) · [Setup & Installation](INSTALL_MAC.md) · [About](ABOUT.md) · [Changelog](CHANGELOG.md) · [Release notes](docs/releases/v1.8.4.md) · [Release readiness](RELEASE-READINESS.md) · [Credits & Licenses](Resources/ThirdPartyNotices.txt)

Application source: [MIT license](LICENSE). HartBeat OS names, logo and artwork have separate [branding rights](BRANDING.md). Third-party technologies retain their own licenses. All app features remain free. When contributions are enabled, 11% of each contribution to this app will directly support Ehsan’s Unity & Peace Mission. No donation payment endpoints are configured.
