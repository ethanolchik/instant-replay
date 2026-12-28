#!/bin/bash
# Zips the built app, with a checksum, into a folder. Usage: scripts/package.sh <folder>
set -euo pipefail
out="$(cd "$1" && pwd)"
cd "$(dirname "$0")/.."
ditto -c -k --norsrc --keepParent build/InstantReplay.app "$out/InstantReplay.zip"
cd "$out"
shasum -a 256 InstantReplay.zip > InstantReplay.zip.sha256
