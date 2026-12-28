<div align="center">

<img src="site/icon.webp" width="96" height="96" alt="">

# Instant Replay

**Catch the bug you just saw.**

A Mac app that saves the last minute of the web app you're building,<br>
so you can rewind a bug and hand it to your coding agent.

[Website](https://replay.ethanolchik.me) · [Download](https://github.com/ethanolchik/instant-replay/releases/latest) · [Report a problem](https://github.com/ethanolchik/instant-replay/issues)

<a href="https://replay.ethanolchik.me"><img src=".github/assets/replay.webp" width="880" alt="A replay of a broken checkout. The timeline plays until the order fails, then rewinds."></a>

</div>

## Install

```bash
curl -fsSL https://replay.ethanolchik.me/install.sh | sh
```

You need macOS 26 or later on Apple silicon, and Chrome, Edge, Brave or Chromium. Run the command again to update.

## How it works

**1. Start your dev server with `replay run`.** Your app opens in its own browser window, and that window is what gets recorded.

```bash
replay run npm run dev
```

**2. When something breaks, press <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>R</kbd>.** You get the last minute on one timeline: the page, clicks, requests, console errors and server output.

**3. Hand it to your coding agent.** Send it from the app, or ask your agent:

> look at my last replay and fix it

## Coding agents

The installer teaches Claude Code, Codex, OpenCode, Gemini and Pi how to look up replays. They use the same commands you can:

| Command | What it does |
| --- | --- |
| `replay show` | Prints the newest replay for the project you're in |
| `replay list` | Lists recent replays |
| `replay show <id>` | Prints one of them |

If you built the app yourself, run `replay skill install` first, or turn on **Let agents look up replays** in Settings.

## Privacy

- Recordings stay on your Mac until you share one. Dictation is turned into text on your Mac too.
- The recorded browser has its own profile, so your normal tabs and logins aren't touched.
- Typed text isn't logged, and common kinds of credentials are removed from logs and diffs.

Removing credentials is best effort, and the video shows whatever was on the page, so check a replay before you share it.

<details>
<summary><b>Build it yourself</b></summary>

<br>

You need Xcode. Click **Install Command** in the app afterwards.

```bash
./scripts/build-app.sh
open build/InstantReplay.app
```

To release a version, push a tag such as `v0.2.0`. It's built, tested and published to replay.ethanolchik.me. Changes to `site/` are published when they're merged.

</details>

## License

[MIT](LICENSE)
