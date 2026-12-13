#!/usr/bin/env bash
# Build the craft apps and collect the products into ./products/<app>/.
#
# Dependencies split in two:
#   github-sourced forks (egui / winit / winprint / craft-ai-integrations /
#     harfbuzz) come from ./vendor — they are tracked in this repo, no
#     github access needed;
#   crates.io crates resolve from your cargo registry — plain crates.io or
#     a mirror both work (the only connectivity a build needs).
#
# Build discipline:
#   - ALL FOUR APPS SHARE ONE TARGET DIR (./target). Their dependency
#     closures overlap ~70% (the four Cargo.locks name 3369 crates in total
#     but only 1146 unique ones — craft-libs, egui, and the whole registry
#     stack are identical), so a shared target compiles that stack ONCE
#     instead of four times.
#   - No app short-circuits the run: every requested app builds even if an
#     earlier one failed, all errors are collected, and one summary is
#     reported at the end (--keep-going gathers every error within an app).
#   - Full cargo output per app is kept in ./target/build-logs/<app>.log,
#     and cargo --timings HTML reports land in ./target/cargo-timings/.
#
# The apps are built sequentially on purpose: cargo holds an exclusive lock
# on the shared target dir for the whole build, so parallel invocations
# would just queue on that lock. Within each build cargo already uses every
# core. The first app compiles the shared stack; the rest only compile
# their own crates, so the sequence stays close to the theoretical minimum.
#
# Environment knobs:
#   CRAFT_TARGET_DIR   where the shared build tree goes (default ./target)
#   CRAFT_FAST_BUILD=1 trade runtime performance for compile speed: drop
#                      thin-LTO and widen codegen-units (via cargo's
#                      CARGO_PROFILE_* env overrides — the upstream release
#                      profiles in the app manifests stay untouched)
#
# Usage: ./build-offline.sh [app ...]     (default: all apps)
#        app = deckcraft | gridcraft | wordcraft | pdfcraft
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APPS="deckcraft gridcraft wordcraft pdfcraft"
TARGETS="${*:-$APPS}"
TARGET_DIR="${CRAFT_TARGET_DIR:-$ROOT/target}"
LOG_DIR="$TARGET_DIR/build-logs"

if [ ! -f "$ROOT/.cargo/config.toml" ] || [ ! -d "$ROOT/vendor" ]; then
  echo "error: vendor layer missing — run scripts/sync-upstream.sh once first" >&2
  exit 1
fi

command -v cargo >/dev/null || { echo "error: cargo not found (Rust toolchain required)" >&2; exit 1; }

mkdir -p "$LOG_DIR"

# Profile overrides: upstream pins lto = "thin" (pdfcraft: codegen-units = 1)
# in its release profiles — right for shipped binaries, slow to compile.
# CARGO_PROFILE_* env vars override those without editing upstream manifests.
if [ "${CRAFT_FAST_BUILD:-0}" = "1" ]; then
  export CARGO_PROFILE_RELEASE_LTO=off
  export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16
  echo "==> CRAFT_FAST_BUILD=1 — thin LTO off, codegen-units 16 (faster compile, slower binaries)"
fi

rm -rf "$ROOT/products"
printf 'run started %s  target dir: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$TARGET_DIR" \
  > "$LOG_DIR/last-run.txt"

FAILED=()
declare -a SUMMARY
for app in $TARGETS; do
  if [ ! -d "$ROOT/$app" ]; then
    echo "error: unknown app '$app' (expected one of: $APPS)" >&2
    exit 1
  fi
  log="$LOG_DIR/$app.log"
  echo "==> build: $app"
  start=$(date +%s)
  if (cd "$ROOT/$app" && CARGO_TARGET_DIR="$TARGET_DIR" \
      cargo build --release --keep-going --timings) \
      > "$log" 2>&1; then
    rc=0
  else
    rc=$?
  fi
  end=$(date +%s)
  elapsed=$((end - start))
  if [ "$rc" -eq 0 ]; then
    compiled=$(grep -c '^   Compiling' "$log" || true)
    line="  OK    $app ${elapsed}s ($compiled crates compiled)"
    SUMMARY+=("$line")
    printf '%s\n' "$line" | tee -a "$LOG_DIR/last-run.txt"
    out="$ROOT/products/$app"
    mkdir -p "$out"
    # With one shared target dir every app's binaries land in the same
    # release/ top level, so "copy all executables" would leak the other
    # apps' binaries into this app's products. Ask cargo for THIS
    # workspace's bin targets instead (metadata --no-deps reads the
    # already-resolved lock only; no build, no network).
    if command -v python3 >/dev/null 2>&1; then
      bins="$( (cd "$ROOT/$app" && cargo metadata --format-version 1 --no-deps) 2>/dev/null \
        | python3 -c 'import json,sys
d = json.load(sys.stdin)
for p in d["packages"]:
    for t in p["targets"]:
        if "bin" in t["kind"]:
            print(t["name"])' || true )"
    else
      bins=""
      echo "==> warning: python3 not found — cannot list $app's bin names precisely;" >&2
      echo "               copying every executable in the shared release dir instead" >&2
    fi
    if [ -n "$bins" ]; then
      printf '%s\n' "$bins" | while IFS= read -r b; do
        if [ -n "$b" ] && [ -f "$TARGET_DIR/release/$b" ]; then
          cp "$TARGET_DIR/release/$b" "$out/"
        fi
      done
    else
      find "$TARGET_DIR/release" -maxdepth 1 -type f -perm -u+x \
        ! -name '*.d' ! -name '*.so' ! -name '*.so.*' ! -name '*.a' ! -name '*.rlib' \
        -exec cp {} "$out/" \;
    fi
    echo "==> $app OK — products/$app: $(ls "$out" | tr '\n' ' ')"
  else
    FAILED+=("$app")
    line="  FAIL  $app ${elapsed}s — log: target/build-logs/$app.log"
    SUMMARY+=("$line")
    printf '%s\n' "$line" | tee -a "$LOG_DIR/last-run.txt"
    echo "==> $app FAILED (continuing with the remaining apps; errors collected below)"
  fi
done

echo
printf 'run finished %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" >> "$LOG_DIR/last-run.txt"
latest_timings="$(ls -t "$TARGET_DIR"/cargo-timings/cargo-timing*.html 2>/dev/null | head -1 || true)"
if [ -n "$latest_timings" ]; then
  echo "cargo --timings report: ${latest_timings#$ROOT/}"
fi
echo
echo "Summary (full logs in target/build-logs/):"
printf '%s\n' "${SUMMARY[@]}"

if [ "${#FAILED[@]}" -gt 0 ]; then
  echo
  echo "FAILURES — first errors per app (full output kept in target/build-logs/):"
  for app in "${FAILED[@]}"; do
    echo "  $app:"
    grep -E '^error' "$LOG_DIR/$app.log" | head -5 | sed 's/^/    /'
    echo "    … full log: target/build-logs/$app.log"
  done
  exit 1
fi

echo
echo "Products in $ROOT/products/:"
find "$ROOT/products" -maxdepth 2 -type f | sed "s|$ROOT/||" | sort
