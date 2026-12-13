# craft-dep-libs — offline build workspace for the ArtCraft apps

Four open-source "Crafting Apps" from [Storytold](https://github.com/storytold),
cloned into one directory, with their dependencies **unified onto a single
local framework checkout**. Everything sourced from GitHub — the app sources,
the framework, the fonts, the UI catalogs, and the egui / winit / winprint
forks — is tracked in this repo, so no GitHub access is ever needed to build.
The only external input is **crates.io itself** (or a mirror of it), which
cargo resolves the normal way.

| repo | pinned release | what it is |
|---|---|---|
| [`deckcraft/`](https://github.com/storytold/deckcraft) | [v0.20.0](https://github.com/storytold/deckcraft/releases/tag/v0.20.0) | presentations & slides |
| [`gridcraft/`](https://github.com/storytold/gridcraft) | [v0.20.0](https://github.com/storytold/gridcraft/releases/tag/v0.20.0) | spreadsheet |
| [`wordcraft/`](https://github.com/storytold/wordcraft) | [v0.21.0](https://github.com/storytold/wordcraft/releases/tag/v0.21.0) | word processor |
| [`pdfcraft/`](https://github.com/storytold/pdfcraft) | [v0.23.2](https://github.com/storytold/pdfcraft/releases/tag/v0.23.2) | PDF editor |

**Status:** all four apps pass `cargo check --workspace` with zero errors;
the fork directory-sources were proven self-contained end to end (a build
with an empty cargo git cache succeeds without touching GitHub).

## Quick start

```bash
# download the zip (Code ▸ Download ZIP) or clone — everything GitHub-sourced
# is tracked: app sources, the framework, the forks, fonts, catalogs
cd craft-dep-libs            # or craft-dep-libs-main/ after unzipping
./build-offline.sh           # builds all four apps, collects them into products/
```

Requirements: Rust >= 1.95, and registry access for the crates.io crates
(plain crates.io or a mirror — this is the only network a build needs).
Binaries land in `products/<app>/` (`deckcraft`, `deckcraft-cli`, …). Every
UI action has a stable command id, so the `*-cli` binaries work for
scripting; the apps also expose MCP servers for agent use.

The build is failure-tolerant: every requested app is built even if an
earlier one fails, each app's full cargo output is kept in
`target/build-logs/<app>.log`, and a summary plus the first errors of any
failed app are printed at the end (`--keep-going` collects all errors of a
single app in one pass). `cargo --timings` HTML reports land in
`target/cargo-timings/` if you want to see where compile time goes. Set
`CRAFT_FAST_BUILD=1` to trade runtime performance for compile speed (drops
thin-LTO, widens codegen-units — the upstream release profiles stay
untouched; cargo's `CARGO_PROFILE_*` env overrides do it).

## Why this exists

Upstream, each app pins its **own rev** of `craft-libs` (the shared framework
monorepo) and matching revs of the egui / winit / winprint forks it owns.
Building several apps side by side would therefore drag in several mutually
incompatible copies of the same crates. This workspace unifies everything:

- **One framework checkout.** `craft-libs/` is pinned to rev `21804e1e`, and
  every app builds against it through a generated
  `[patch."https://github.com/storytold/craft-libs"]` section that maps all
  258 member crates to local paths.
- **One rev per fork.** Every egui / winit / winprint fork line in every app
  manifest is repinned to the rev the unified checkout expects (matched by
  crate name + URL — the ecosystem legitimately pins different revs of the
  same fork repo for different crates, e.g. winprint vs craft-winprint-gdi).
- **Local paths for vendored forks.** `craft-libs/vendor/*` (krilla, hayro, …)
  and the harfbuzz fork (`vendor/harfbuzz/`, a slim `src/` + `rust/` repo
  checkout — its `-sys` crate's build script compiles `../../src` against the
  repository tree, so it can't be an isolated crate) are patched to local
  paths instead of upstream's git-rev pins of the same repos — otherwise two
  craft-libs revs would coexist in one build.
- **Shared vendor directory for the forks.** `vendor/` (~23 MB) holds the
  git-sourced pieces: the egui fork (11 crates), winit, winprint.rs (two
  revs), craft-ai-integrations as vendored crate dirs, plus the slim
  harfbuzz repo checkout, wired in by per-URL directory sources in the root
  `.cargo/config.toml` (generated from all four apps' `Cargo.lock`s, so
  every app's forks are covered). crates.io crates are deliberately **not**
  vendored: they resolve from the registry or mirror like any normal build,
  which keeps the repo at ~380 MB instead of 1.5 GB.
- **Local font / i18n checkouts.** `craft-fonts/` and `craft-i18n/` are the
  build inputs upstream reads via `CRAFT_FONTS_DIR` / `CRAFT_I18N_DIR`; a
  plain build embeds them instead of falling back to system fonts / English.

kurbo and skrifa are deliberately left on crates.io: upstream app releases
also resolve them from crates.io (a git dependency's own `[patch]` does not
propagate to the depending workspace), so repinning them would diverge from
the builds upstream actually tests.

## What unification cost

The apps were cut weeks apart against a fast-moving framework, so three of
them needed small source adaptations to compile against the unified rev.
They live in `scripts/app-patches/<app>/*.patch` and are replayed
automatically on every sync; once upstream ships the same adaptation in a
release, the patch simply stops applying and is skipped.

- `deckcraft` — 3 spots: fields `craft-pptx` gained (`save_subset_fonts`,
  chart deleted/hidden flags, `LegendEntry::deleted`), all written with the
  conservative default; one of these mirrors an upstream fix commit.
- `gridcraft` — 1 spot: an `egui::Shape::PaintChunk` match arm (the fork's
  new pre-tessellated shape chunk), rotated copy-on-write like `Shape::Mesh`.
- `pdfcraft` — ~76 spots across 10 root patterns: the `CaretAffinity`
  text-cursor rework in 4 editor hosts, `CollectionEvent::Selection`
  tuple→struct, shell slots gaining version closures, the dialog-stack trait
  split (`HostedUnsavedChangesDialog`), `ParseLegacy`'s multi-file contract,
  and assorted field/parameter additions — each mapped to the new API's
  semantics rather than stubbed.

## Layout

```
deckcraft/ gridcraft/ wordcraft/ pdfcraft/   app repos (pinned to release tags)
craft-libs/    shared framework — every app builds against this ONE checkout
craft-fonts/   optional font embedding input (tracks origin/main)
craft-i18n/    optional UI catalogs (pinned like upstream does)
vendor/        git-fork sources only (generated, do not edit); crates.io
               crates resolve from your registry / mirror instead
.cargo/config.toml   fork directory sources + fonts/i18n env (generated)
products/      build outputs, collected here (created by build-offline.sh)
target/        shared build tree for ALL FOUR apps + build-logs/ (created)
scripts/       the tooling (see below)
build-offline.sh     build entry point — all four apps, then products/
```

Each app directory carries upstream's files as committed at its release tag,
plus the small source patches — nothing upstream is forked or rewritten; the
unification lives entirely in a generated patch layer (marked
`unified-deps patch layer` in each app's `Cargo.toml`) plus those patches.

### Git-integrated mode (for syncing)

This repo is a **flat snapshot**: the app directories have no `.git`, which
is exactly what makes the GitHub zip a complete, buildable tree. To follow upstream
instead, bootstrap a git-integrated workspace elsewhere with
`scripts/bootstrap.sh` (from a clone of this scripts repo, or the original
checkout). That gives each app its `.git` back, and `scripts/sync-upstream.sh`
can then pull the newest release tags, re-pin `craft-libs`, replay patches,
re-vendor and verify — producing a new self-contained snapshot to commit.

## Usage

```bash
./scripts/bootstrap.sh        # first setup (clones what's missing)
./scripts/sync-upstream.sh    # follow upstream: pin to latest releases, re-vendor forks
./build-offline.sh            # build all four apps -> products/
./build-offline.sh pdfcraft   # build one app -> products/pdfcraft/
```

Sync details worth knowing:

- release tags are found via `git ls-remote` and nightly tags
  (`v0.23.2-nightly.*`) are excluded;
- `craft-libs` is re-pinned to the **newest** rev the new releases
  reference, `craft-i18n` to the newest `craft-i18n.rev` across the app
  manifests;
- the dependency patch layer is regenerated for the new checkouts
  (`scripts/gen-patch.sh`, idempotent) and the app source patches are
  replayed;
- vendoring keeps only the git-sourced crates: cargo's "patch was not
  used" warnings for git-sourced patches are turned into manifest
  deletions (an unused patch stays in `Cargo.lock` but is skipped by
  `cargo vendor`, which breaks resolution later), and the per-URL
  directory sources in `.cargo/config.toml` are regenerated from all four
  apps' `Cargo.lock`s.

## Scripts

| script | needs network | does |
|---|---|---|
| `build-offline.sh` | registry only | `cargo build --release` per app into ONE shared `target/` (the four apps' dependency closures overlap ~70%, so the shared stack compiles once), then collect each app's binaries into `products/<app>/`; full logs in `target/build-logs/`, failures never short-circuit the run |
| `scripts/bootstrap.sh` | yes (GitHub) | build a **git-integrated** workspace elsewhere (clones apps with their `.git`) |
| `scripts/sync-upstream.sh` | yes (GitHub) | in a git-integrated workspace: pin to latest releases, unify deps, re-vendor forks, verify |
| `scripts/gen-patch.sh` | no | (re)generate the dependency patch layer for the current checkouts |

## Troubleshooting

- **`cargo build` can't fetch crates / "no matching package"** — crates.io
  crates are not vendored; they resolve from your cargo registry. Point
  cargo at your mirror (a `[source.crates-io]` replacement in
  `~/.cargo/config.toml` or `CARGO_HOME` config) and the build works in a
  network-isolated environment. The GitHub-sourced forks never touch the
  network — they come from `vendor/`.
- **Build artifacts pile up** — all four apps share the single `target/`
  tree at the repo root (that is what makes their ~70%-overlapping
  dependency stack compile once). Set `CRAFT_TARGET_DIR=/some/where` to
  move it; delete it any time — everything in it is regenerable. Final
  binaries are always collected into `products/<app>/`.
- **`sync-upstream.sh` refuses to run** — you are on the flat snapshot
  (no `.git` in the app dirs). Build as-is, or bootstrap a git-integrated
  workspace to follow upstream.
- **Rust too old** — every crate requires Rust ≥ 1.95 (`rust-version` in the
  manifests). `rustup update stable` fixes it; no toolchain is pinned, so
  any newer stable works.
- **Fonts or translations missing in the built app** — `craft-fonts/` and
  `craft-i18n/` are tracked at the repo root and wired up by the root
  `.cargo/config.toml`; keep the tree intact and they embed automatically.
- **A sync applies fewer source patches than before** — that's the happy
  path: upstream shipped the same adaptation in a newer release, so the
  patch no longer applies and is skipped.

## Licensing

Each app is MIT OR Apache-2.0 (see the `LICENSE-*` files inside each repo).
This workspace's glue (scripts, patch files) follows the same dual license.
Artwork and fonts carry their own notices inside the respective repos.
