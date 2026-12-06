#!/usr/bin/env bash
# Build gbdoom and publish it to the Pages repo's gbdoom/ folder: https://<pages>/gbdoom/
# Copies the browser player (web/*, with the ROM as gbdoom.gbc). Nothing else in that repo is touched.
# usage: WAD=/path/to/doom.wad [LEVEL=E1M1] ./deploy-web.sh [--no-push] [pages-repo-dir]
#   pages-repo-dir defaults to ../fireflyk64.github.io (or $PAGES_DIR)
set -euo pipefail
PUSH=1
if [[ "${1:-}" == "--no-push" ]]; then PUSH=0; shift; fi
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PAGES="$(cd "${1:-${PAGES_DIR:-$HERE/../fireflyk64.github.io}}" && pwd)"
[[ -d "$PAGES/.git" ]] || { echo "not a git checkout: $PAGES" >&2; exit 1; }
: "${WAD:?set WAD to a Doom WAD}"
make -C "$HERE" WAD="$WAD" LEVEL="${LEVEL:-E1M1}" web >/dev/null
git -C "$PAGES" pull --rebase -q
mkdir -p "$PAGES/gbdoom"
cp "$HERE"/web/* "$PAGES/gbdoom/"
cd "$PAGES"
git add gbdoom
if git diff --cached --quiet; then echo "nothing changed"; exit 0; fi
git commit -q -m "Update gbdoom" -m "Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_017gBStWsBvfCyDVA3WecvbG"
if (( PUSH )); then git push -q; echo "pushed -> https://$(basename "$PAGES")/gbdoom/"; else echo "committed, not pushed"; fi
