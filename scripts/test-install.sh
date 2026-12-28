#!/bin/bash
# Runs the real install script against a local copy of the site, inside a temporary folder.
# Usage: scripts/test-install.sh <site folder with InstantReplay.zip>
set -euo pipefail
site="$(cd "$1" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"; kill "$server" 2>/dev/null || true' EXIT
mkdir -p "$tmp/home/.claude" "$tmp/apps" "$tmp/bin"
port=$((20000 + RANDOM % 20000))
python3 -m http.server "$port" --bind 127.0.0.1 --directory "$site" >/dev/null 2>&1 &
server=$!
for _ in $(seq 50); do curl -fs "http://127.0.0.1:$port/" >/dev/null && break; sleep 0.1; done

install() {
  curl -fsSL "http://127.0.0.1:$port/install.sh" | HOME="$tmp/home" PATH="$tmp/bin:$PATH" INSTANT_REPLAY_OPEN=0 \
    INSTANT_REPLAY_URL="${1:-http://127.0.0.1:$port}" INSTANT_REPLAY_APPS="$tmp/apps" INSTANT_REPLAY_BIN="$tmp/bin" sh
}
check() { if ! eval "$2"; then echo "FAILED: $1" >&2; exit 1; fi; echo "ok: $1"; }

install
check "the app is installed and signed" 'codesign --verify --deep --strict "$tmp/apps/InstantReplay.app"'
check "macOS won't block it" '! xattr -r "$tmp/apps/InstantReplay.app" | grep -q quarantine'
check "the command runs" '"$tmp/bin/replay" help | grep -q "replay show"'
check "agents know about it" 'test -f "$tmp/home/.agents/skills/instant-replay/SKILL.md" && test -f "$tmp/home/.claude/skills/instant-replay/SKILL.md"'

install >/dev/null
check "running it again updates in place" '"$tmp/bin/replay" help >/dev/null && [ "$(ls "$tmp/apps")" = InstantReplay.app ]'

rm "$tmp/bin/replay"; echo "someone else's" > "$tmp/bin/replay"
install >/dev/null
check "another replay command is left alone" '[ "$(cat "$tmp/bin/replay")" = "someone else'"'"'s" ]'

if install "http://127.0.0.1:$port/missing" >/dev/null 2>&1; then echo "FAILED: a bad download was accepted" >&2; exit 1; fi
check "a failed download leaves the old app alone" 'codesign --verify --deep --strict "$tmp/apps/InstantReplay.app"'
