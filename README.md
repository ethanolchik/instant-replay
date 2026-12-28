# Instant Replay

Save the last minute of a bug after it happens, on macOS.

Instant Replay keeps a rolling recording of a web app you're developing: the
page, clicks, requests, console errors and your dev server's output. When
something breaks, press ⌃⌥R to keep it, review it on one timeline, and hand it
to your coding agent.

## Build and run

Needs macOS 26 or later, Xcode, and Chrome, Edge, Brave or Chromium.

```bash
./scripts/build-app.sh
open build/InstantReplay.app
```

Click **Install Command** in the app, then start your dev server through it. Your
app opens in a separate browser window, which is the one that gets recorded:

```bash
replay run npm run dev
```

## Use it with a coding agent

Send a replay from the app, or let your agent look replays up itself. Turn on
**Let agents look up replays** in Settings, or run:

```bash
replay skill install
```

Then ask Claude Code, Codex, OpenCode, Gemini or Pi to "look at my last replay".
It runs `replay show`, which prints the newest replay for the project you're in.

## Privacy

Recordings stay on your Mac, and dictation is turned into text there too. The recorded browser uses its own profile, so your
normal tabs and logins aren't touched. Typed text isn't logged, and common kinds
of credentials are removed from logs and diffs. That removal is best effort, and
the video shows whatever was on the page, so check a replay before sharing it.
