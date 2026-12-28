#!/bin/sh
# Installs Instant Replay: curl -fsSL https://replay.ethanolchik.me/install.sh | sh
# Run it again to update. Nothing here needs sudo.
set -eu

url="${INSTANT_REPLAY_URL:-https://replay.ethanolchik.me}"
apps="${INSTANT_REPLAY_APPS:-/Applications}"
bin="${INSTANT_REPLAY_BIN:-}"

say() { printf '%s\n' "$*"; }
fail() { printf 'Instant Replay: %s\n' "$*" >&2; exit 1; }

# Everything is in a function so a download that's cut short can't run half the script.
main() {
  [ "$(uname -s)" = Darwin ] || fail "this only runs on macOS."
  [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = 1 ] || fail "this needs a Mac with Apple silicon."
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 26 ] || fail "this needs macOS 26 or later."

  if [ ! -w "$apps" ]; then
    apps="$HOME/Applications"
    mkdir -p "$apps"
  fi
  app="$apps/InstantReplay.app"
  if pgrep -f "$app/Contents/MacOS/InstantReplay" >/dev/null 2>&1; then
    fail "it's open. Quit it from its menu bar icon, then run this again."
  fi

  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  say "Downloading Instant Replay..."
  curl -fsSL "$url/InstantReplay.zip" -o "$tmp/InstantReplay.zip" || fail "the download failed."
  curl -fsSL "$url/InstantReplay.zip.sha256" -o "$tmp/InstantReplay.zip.sha256" || fail "the download failed."
  (cd "$tmp" && shasum -a 256 -c InstantReplay.zip.sha256 >/dev/null 2>&1) || fail "the download was damaged. Try again."
  ditto -x -k "$tmp/InstantReplay.zip" "$tmp/unzipped"
  codesign --verify --deep --strict "$tmp/unzipped/InstantReplay.app" 2>/dev/null || fail "the download was damaged. Try again."

  # Keep the old copy until the new one is in place.
  if [ -e "$app" ]; then mv "$app" "$tmp/old.app"; fi
  if ! mv "$tmp/unzipped/InstantReplay.app" "$app"; then
    if [ -e "$tmp/old.app" ]; then mv "$tmp/old.app" "$app"; fi
    fail "couldn't write to $apps."
  fi
  say "Installed $app"

  link_command
  "$app/Contents/Helpers/replay" skill install >/dev/null &&
    say "Told your coding agents how to look up replays. Undo with: replay skill remove"
  if [ "${INSTANT_REPLAY_OPEN:-1}" = 1 ]; then open "$app"; fi
  say ""
  say "Start your dev server with:  replay run npm run dev"
}

link_command() {
  if [ -z "$bin" ]; then
    bin="$HOME/.local/bin"
    for folder in /opt/homebrew/bin /usr/local/bin; do
      if [ -w "$folder" ]; then bin="$folder"; break; fi
    done
  fi
  mkdir -p "$bin"
  # Only replace a link that points at another copy of this app.
  if [ -e "$bin/replay" ] || [ -L "$bin/replay" ]; then
    case "$(readlink "$bin/replay" || true)" in
      */InstantReplay.app/Contents/Helpers/replay) rm "$bin/replay" ;;
      *) say "There's already a different replay command in $bin, so it was left alone."; return ;;
    esac
  fi
  ln -s "$app/Contents/Helpers/replay" "$bin/replay"
  say "Added the replay command to $bin"
  case ":$PATH:" in
    *":$bin:"*) ;;
    *) say "Add it to your PATH with:  echo 'export PATH=\"$bin:\$PATH\"' >> ~/.zshrc" ;;
  esac
}

main
