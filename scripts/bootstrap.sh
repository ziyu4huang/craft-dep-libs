#!/usr/bin/env bash
# One-time bootstrap: clone anything missing, then delegate to sync-upstream.sh
# (pin to latest releases, apply the unified-deps patch layer, vendor the git
# forks, verify).
# Needs network. Afterwards ./build-offline.sh needs only registry (mirror)
# access for crates.io crates — every GitHub-sourced piece is local.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPOS="deckcraft gridcraft wordcraft pdfcraft craft-libs craft-fonts craft-i18n"

for repo in $REPOS; do
  if [ ! -d "$ROOT/$repo/.git" ]; then
    echo "==> cloning $repo"
    git clone -q "https://github.com/storytold/$repo.git" "$ROOT/$repo"
  else
    echo "==> $repo already present"
  fi
done

exec "$ROOT/scripts/sync-upstream.sh"
