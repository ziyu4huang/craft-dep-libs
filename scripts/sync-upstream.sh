#!/usr/bin/env bash
# Sync every repo to its latest upstream release, re-apply the unified-deps
# patch layer, re-vendor the git forks, and verify the build.
#
# This is the only step that needs github access. Afterwards ./build-offline.sh
# builds everything from the local vendor/ (forks) plus the cargo registry /
# mirror (crates.io crates are deliberately not vendored — see step 7).
#
#   ./scripts/sync-upstream.sh             full sync + verify
#   ./scripts/sync-upstream.sh --check     dry-run: show what would change
#
# Layout assumed (relative to this script's ..):
#   deckcraft/ gridcraft/ wordcraft/ pdfcraft/   app repos (pinned to tags)
#   craft-libs/   shared framework — ALL apps are patched onto THIS checkout
#   craft-fonts/  optional font embedding input
#   craft-i18n/   optional UI catalog checkout (pinned like upstream does)
#   vendor/       git-fork sources only (egui / winit / winprint / …);
#                 registry crates resolve from crates.io / a mirror instead
#   .cargo/config.toml   fork directory sources + env for local fonts/i18n
#
# This script drives the app repos' git (checkout release tags, replay
# patches), so it needs a git-integrated workspace — one where each app
# still has its own .git (what scripts/bootstrap.sh builds). A zip/download
# snapshot of this repo is flat (no .git): build it as-is instead.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APPS="deckcraft gridcraft wordcraft pdfcraft"
LIBS="$ROOT/craft-libs"
I18N="$ROOT/craft-i18n"
FONTS="$ROOT/craft-fonts"
STAGING="$ROOT/.vendor-staging"
UPSTREAM="https://github.com/storytold"

log() { printf '\n[%ds] ==> %s\n' "${SECONDS:-0}" "$*"; }

DO_RUN=1
if [ "${1:-}" = "--check" ] || [ "${1:-}" = "-n" ]; then
  DO_RUN=0
  log "dry run — showing what a sync would do, touching nothing"
fi

# ---- 0. git-integrated workspace check (git-driven sync only) ----
if [ "$DO_RUN" = 1 ]; then
  for app in $APPS; do
    if [ ! -d "$ROOT/$app/.git" ]; then
      echo "error: $app has no .git — this workspace is a flat snapshot (from a zip download)," >&2
      echo "       so git-driven syncing is unavailable. Build it as-is with ./build-offline.sh," >&2
      echo "       or bootstrap a git-integrated workspace from the scripts repo and sync there." >&2
      exit 1
    fi
  done
fi

# ---- 1. apps: find the newest vX.Y.Z release tag ----
# Nightly tags (v0.20.0-nightly.*) sort above their stable tag; exclude them.
latest_tag() { # $1 = repo URL; no local .git needed
  git ls-remote --tags "$1" 'v[0-9]*' \
    | sed 's#.*refs/tags/##' | grep -v '\^{}' | grep -v 'nightly' | sort -V | tail -1
}

# The version an app currently sits at (its Cargo.toml workspace version).
current_version() {
  grep -m1 '^version' "$ROOT/$1/Cargo.toml" | sed 's/^version = "\(.*\)"/\1/'
}

declare -a TAG_SUMMARY
FAILED=()
for app in $APPS; do
  tag="$(latest_tag "$UPSTREAM/$app.git")"
  [ -n "$tag" ] || { echo "error: no v* tag found for $app" >&2; exit 1; }
  cur="v$(current_version "$app")"
  if [ "$DO_RUN" = 0 ]; then
    if [ "$tag" = "$cur" ]; then
      TAG_SUMMARY+=("  $app $tag (up to date)")
    else
      TAG_SUMMARY+=("  $app $cur -> $tag  WOULD UPDATE")
    fi
    continue
  fi
  log "fetching $app"
  git -C "$ROOT/$app" fetch origin --tags --force -q
  APP_TAG["$app"]="$tag"
  TAG_SUMMARY+=("  $app $tag")
  if [ "$tag" != "$cur" ] || ! git -C "$ROOT/$app" describe --tags --exact-match >/dev/null 2>&1; then
    git -C "$ROOT/$app" checkout -qf "$tag"
    echo "$app -> $tag"
  else
    echo "$app already at $tag"
  fi
done

if [ "$DO_RUN" = 0 ]; then
  printf 'would pin:\n'; printf '%s\n' "${TAG_SUMMARY[@]}"
  echo "craft-libs would move to the newest craft-libs rev referenced above."
  echo "re-run without --check to apply."
  exit 0
fi

# ---- 2. replay the app source patches (adapts each tag to the unified libs) ----
# A patch stops applying once upstream ships the same adaptation itself —
# that is the happy path and just skips. --3way rides out upstream drift in
# the surrounding lines; anything still failing is reported at the end.
log "applying app source patches"
for app in $APPS; do
  patch_dir="$ROOT/scripts/app-patches/$app"
  [ -d "$patch_dir" ] || continue
  for patch_file in "$patch_dir"/*.patch; do
    [ -e "$patch_file" ] || continue
    if git -C "$ROOT/$app" apply --check "$patch_file" 2>/dev/null; then
      git -C "$ROOT/$app" apply "$patch_file"
      echo "  $app: applied $(basename "$patch_file")"
    elif git -C "$ROOT/$app" apply --3way "$patch_file" >/dev/null 2>&1; then
      echo "  $app: applied $(basename "$patch_file") (3-way, upstream drifted near it)"
    else
      echo "  $app: skipped $(basename "$patch_file") (already applied or upstream changed)"
    fi
  done
done

# ---- 3. craft-libs: pin to the newest rev the new releases reference ----
log "fetching craft-libs"
git -C "$LIBS" fetch origin -q
NEWEST_LIBS_REV=""
NEWEST_LIBS_DATE=0
for app in $APPS; do
  revs="$(git -C "$ROOT/$app" grep -hoE 'craft-libs", rev = "[0-9a-f]{40}' HEAD -- Cargo.toml \
    | grep -oE '[0-9a-f]{40}' | sort -u || true)"
  for rev in $revs; do
    date="$(git -C "$LIBS" log -1 --format=%ct "$rev" 2>/dev/null || echo 0)"
    if [ "$date" -gt "$NEWEST_LIBS_DATE" ]; then
      NEWEST_LIBS_DATE="$date"; NEWEST_LIBS_REV="$rev"
    fi
  done
done
if [ -n "$NEWEST_LIBS_REV" ] && [ "$NEWEST_LIBS_REV" != "$(git -C "$LIBS" rev-parse HEAD)" ]; then
  git -C "$LIBS" checkout -qf "$NEWEST_LIBS_REV"
  echo "craft-libs -> $NEWEST_LIBS_REV"
else
  echo "craft-libs stays at $(git -C "$LIBS" rev-parse --short HEAD)"
fi

# ---- 3b. harfbuzz fork: refresh the slim repo checkout ----
# harfbuzz-subset-sys' build.rs compiles ../../src against the repository
# tree, so it cannot be vendored as an isolated crate (gen-patch.sh patches
# it to ../vendor/harfbuzz/rust/<crate> instead). Keep src/ + rust/ in sync
# with whatever rev craft-libs pins.
log "refreshing harfbuzz fork checkout"
HB_REV="$(grep -m1 'harfbuzz-subset-sys' "$LIBS/Cargo.toml" | sed -n 's/.*rev = "\([0-9a-f]\{40\}\)".*/\1/p')"
if [ -n "$HB_REV" ]; then
  if [ "$(cat "$ROOT/vendor/harfbuzz/.rev" 2>/dev/null || true)" != "$HB_REV" ] \
     || [ ! -d "$ROOT/vendor/harfbuzz/src" ]; then
    tmp="$(mktemp -d)"
    git init -q "$tmp"
    git -C "$tmp" fetch -q --depth 1 https://github.com/storytold/harfbuzz.git "$HB_REV" \
      || git -C "$tmp" fetch -q https://github.com/storytold/harfbuzz.git
    rm -rf "$ROOT/vendor/harfbuzz.tmp"
    mkdir -p "$ROOT/vendor/harfbuzz.tmp"
    git -C "$tmp" archive "$HB_REV" src rust | tar -x -C "$ROOT/vendor/harfbuzz.tmp"
    echo "$HB_REV" > "$ROOT/vendor/harfbuzz.tmp/.rev"
    rm -rf "$ROOT/vendor/harfbuzz"
    mv "$ROOT/vendor/harfbuzz.tmp" "$ROOT/vendor/harfbuzz"
    rm -rf "$tmp"
    echo "harfbuzz fork -> $HB_REV"
  else
    echo "harfbuzz fork already at $HB_REV"
  fi
else
  echo "warning: craft-libs pins no harfbuzz rev — skipping checkout refresh" >&2
fi

# ---- 4. craft-i18n: pin to the newest SHA the new releases reference ----
if [ -d "$I18N" ]; then
  log "fetching craft-i18n"
  git -C "$I18N" fetch origin -q
  NEWEST_I18N_SHA=""
  NEWEST_I18N_DATE=0
  for app in $APPS; do
    if rev="$(git -C "$ROOT/$app" show HEAD:craft-i18n.rev 2>/dev/null)" && [ -n "$rev" ]; then
      date="$(git -C "$I18N" log -1 --format=%ct "$rev" 2>/dev/null || echo 0)"
      if [ "$date" -gt "$NEWEST_I18N_DATE" ]; then
        NEWEST_I18N_DATE="$date"; NEWEST_I18N_SHA="$rev"
      fi
    fi
  done
  if [ -n "$NEWEST_I18N_SHA" ] && [ "$NEWEST_I18N_SHA" != "$(git -C "$I18N" rev-parse HEAD)" ]; then
    git -C "$I18N" checkout -qf "$NEWEST_I18N_SHA"
    echo "craft-i18n -> $NEWEST_I18N_SHA"
  fi
fi

# ---- 5. craft-fonts: tracking branch HEAD (no release tags upstream) ----
if [ -d "$FONTS" ]; then
  log "fetching craft-fonts"
  git -C "$FONTS" fetch origin -q
  git -C "$FONTS" checkout -qf origin/HEAD 2>/dev/null || git -C "$FONTS" checkout -qf origin/main
  echo "craft-fonts -> $(git -C "$FONTS" rev-parse --short HEAD)"
fi

# ---- 6. re-apply the unified-deps dependency patch layer ----
log "applying unified-deps patch layer"
"$ROOT/scripts/gen-patch.sh" $APPS

# ---- 7. vendor the git forks into a single shared vendor/ directory ----
log "vendoring git-fork dependencies"
# Registry crates are NOT vendored (they resolve from crates.io / a mirror at
# build time); only the github-sourced forks are kept, so a full cargo vendor
# pass is still run to obtain the exact pinned checkouts. Remove the root
# config first: its source replacement would resolve the forks back to
# whatever revs are already in vendor/, and the output config would describe
# those stale revs instead of the unified ones.
rm -f "$ROOT/.cargo/config.toml"
rm -rf "$STAGING" "$ROOT/vendor"
mkdir -p "$STAGING" "$ROOT/vendor"

# Upstream patch.crates-io entries can outlive their use: after unifying
# craft-libs, some git-sourced patches (e.g. egui_demo_lib) are no longer
# referenced by the crate graph. Cargo warns "patch was not used", skips
# them when vendoring, but still records them in Cargo.lock — so offline
# resolution later fails on the missing vendored copy. Fix: drop those patch
# lines and re-vendor. Unused PATH-sourced patches are harmless (path crates
# never enter vendor/).
vendor_round() {
  local failed=0 pids=()
  for app in $APPS; do
    echo "  vendor: $app"
    rm -f "$ROOT/$app/Cargo.lock"
    ( cd "$ROOT/$app" && cargo vendor --versioned-dirs "$STAGING/$app" \
        > "$STAGING/$app.config.txt" 2> "$STAGING/$app.vendor.err" ) &
    pids+=($!)
  done
  for pid in "${pids[@]}"; do wait "$pid" || failed=1; done
  for app in $APPS; do
    if [ -s "$STAGING/$app.vendor.err" ] && grep -q '^error' "$STAGING/$app.vendor.err"; then
      failed=1
      echo "vendor failed for $app:" >&2
      grep -E '^error' "$STAGING/$app.vendor.err" | head -3 >&2
    fi
  done
  return $failed
}

ROUND=0
while :; do
  ROUND=$((ROUND + 1))
  [ $ROUND -gt 4 ] && { echo "error: vendor did not converge" >&2; exit 1; }
  vendor_round || exit 1
  UNUSED_GIT="$(cat "$STAGING"/*.vendor.err 2>/dev/null \
    | grep -oE 'patch `[A-Za-z_0-9.-]+ v[^`]*\([^)]*github\.com[^)]*\)' \
    | sed -E 's/patch `([A-Za-z_0-9.-]+) v.*/\1/' | sort -u || true)"
  [ -z "$UNUSED_GIT" ] && break
  log "round $ROUND: dropping unused git-source patches: $(echo "$UNUSED_GIT" | tr '\n' ' ')"
  for app in $APPS; do
    printf '%s\n' "$UNUSED_GIT" | while IFS= read -r name; do
      sed -i '' "/^${name} = { git = /d" "$ROOT/$app/Cargo.toml"
    done
  done
done

# Merge staging outputs: same crate+version is byte-identical, plain copy is safe.
for app in $APPS; do
  cp -R "$STAGING/$app/" "$ROOT/vendor/" 2>/dev/null || true
done

# Keep ONLY the git-sourced crates (the storytold forks: egui, winit,
# winprint.rs, craft-ai-integrations, harfbuzz). Registry crates are dropped:
# they resolve from crates.io (or a mirror) like any normal build, and
# vendoring them would add ~1 GB of source the repo never needs to carry.
GIT_PKGS="$(for app in $APPS; do cat "$ROOT/$app/Cargo.lock"; done | awk '
  /^\[\[package\]\]/{if (src == "git") print name, ver; name = ""; ver = ""; src = ""}
  /^name = /{name = $3; gsub(/"/, "", name)}
  /^version = /{ver = $3; gsub(/"/, "", ver)}
  /^source = "git/{src = "git"}
  END{if (src == "git") print name, ver}
' | sort -u)"
printf '%s\n' "$GIT_PKGS" | awk '{print $1 "-" $2}' > "$STAGING/git-keep.txt"
# vendor/harfbuzz is a repo checkout (src/ + rust/), not a crate dir — keep it.
printf 'harfbuzz\n' >> "$STAGING/git-keep.txt"
for d in "$ROOT"/vendor/*; do
  grep -qx "$(basename "$d")" "$STAGING/git-keep.txt" || rm -rf "$d"
done
echo "vendor kept (git forks only): $(ls "$ROOT/vendor" | wc -l | tr -d ' ') crates, $(du -sh "$ROOT/vendor" | cut -f1)"

# Root cargo config: one directory-source block per git URL+rev found in the
# four Cargo.locks (keyed exactly as cargo itself writes them), replacing each
# github source with ./vendor. crates.io is NOT redirected — it resolves from
# the registry / mirror. Writing it from the locks (instead of copying one
# app's vendor config) covers every app's forks, even ones deckcraft's run
# never saw.
mkdir -p "$ROOT/.cargo"
{
  for app in $APPS; do
    grep -h '^source = "git+' "$ROOT/$app/Cargo.lock" || true
  done | sed 's/^source = "git+//; s/"$//; s/#.*$//' | sort -u \
  | while IFS= read -r key; do
      case "$key" in *\?rev=*) ;; *)
        echo "warning: git source without ?rev= pin skipped: $key" >&2; continue ;;
      esac
      url="${key%%\?*}"
      rev="${key##*\?rev=}"
      printf '[source."git+%s"]\ngit = "%s"\nrev = "%s"\nreplace-with = "craft-vendor"\n\n' "$key" "$url" "$rev"
    done
  printf '[source.craft-vendor]\ndirectory = "vendor"\n'
  cat <<'EOF'

[env]
# Shared local checkouts, relative to this directory.
CRAFT_FONTS_DIR = { value = "craft-fonts", relative = true }
CRAFT_I18N_DIR = { value = "craft-i18n", relative = true }
EOF
} > "$ROOT/.cargo/config.toml"
rm -rf "$STAGING"

# ---- 8. verify builds, all four, then report once ----
# Plain check (no --offline): registry crates resolve from crates.io / the
# configured mirror — same path a real build takes. The fork directory
# sources are local either way. All apps check into ONE shared target dir
# (same trick as build-offline.sh): the ~70%-overlapping dependency stack
# compiles once instead of four times. The four checks are launched in
# parallel but cargo serializes them on the target-dir lock — that is fine:
# the first check compiles the shared stack on all cores, the rest find it
# warm and finish quickly.
log "verifying builds (shared target dir)"
declare -a VERIFY_PIDS
for app in $APPS; do
  ( cd "$ROOT/$app" && CARGO_TARGET_DIR="$ROOT/target" \
      cargo check --workspace --keep-going -q > "$ROOT/.vendor-staging-verify-$app.log" 2>&1 ) &
  VERIFY_PIDS+=($!)
done
VERIFY_FAIL=0
for i in "${!APPS}"; do
  app="${APPS[$i]}"
  if wait "${VERIFY_PIDS[$i]}"; then
    echo "  check: $app OK"
  else
    VERIFY_FAIL=1
    echo "  check: $app FAILED"
    echo "    first errors:"
    grep -E '^error' "$ROOT/.vendor-staging-verify-$app.log" | head -3 | sed 's/^/      /'
  fi
  rm -f "$ROOT/.vendor-staging-verify-$app.log"
done

log "done — current pins"
printf '%s\n' "${TAG_SUMMARY[@]}"
echo "  craft-libs $(git -C "$LIBS" rev-parse --short HEAD)"
[ -d "$I18N" ] && echo "  craft-i18n $(git -C "$I18N" rev-parse --short HEAD)"

if [ "$VERIFY_FAIL" = 1 ]; then
  echo
  echo "SOME OFFLINE CHECKS FAILED — see the errors above. The pins and vendor" >&2
  echo "are in place; fixing the reported source mismatches is the next step." >&2
  exit 1
fi
