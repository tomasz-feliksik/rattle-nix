# rattle-nix — run inside a dev shell: `nix develop .#ci --command just <recipe>`
# (the default shell carries the SDK, so entering it needs the compiler).

# ==============================================================================
# Default
# ==============================================================================

[private]
default:
    @just --list

# ==============================================================================
# Configuration
# ==============================================================================

SYSTEM := "x86_64-linux"

# ==============================================================================
# Build & Test
# ==============================================================================

# Format every tracked file
fmt:
    nix fmt

# Formatting gate (read-only). treefmt has no check mode and its cache cannot
# see prettier's config file, so this formats a scratch copy of the tracked
# tree with --no-cache and reports what would change.
fmt-check:
    #!/usr/bin/env bash
    set -euo pipefail
    work="$(mktemp -d)"
    trap 'rm -rf "$work"' EXIT
    git ls-files -z | xargs -0 cp --parents -P -t "$work"
    if nix fmt -- --working-dir "$work" --no-cache --fail-on-change >/dev/null 2>&1; then
        exit 0
    fi
    echo "Formatting differences — run 'just fmt' to apply:" >&2
    git ls-files -z | while IFS= read -r -d '' f; do
        cmp -s "$f" "$work/$f" || echo "  $f" >&2
    done
    exit 1

# Markdown lint (read-only)
markdown-lint:
    markdownlint-cli2 "**/*.md"

# Nix static analysis (read-only)
nix-lint:
    statix check .

# Evaluate every output without building anything
eval:
    nix flake check --no-build

lint: fmt-check markdown-lint nix-lint eval

# Milestone A: pinned nightly links a static musl binary with rust-lld
test-toolchain:
    nix build -L --no-link .#checks.{{ SYSTEM }}.toolchain

test: test-toolchain

# Milestone B: build AnTT (~15 min, ~9 GiB, single-core-bound by upstream's
# fat LTO) and check the README's Bag example, accepted and refuted. Opt-in:
# too slow for the hosted CI runner, so not part of `test`.
test-antt:
    nix build -L --no-link .#checks.{{ SYSTEM }}.antt

# Regenerate packages/bazel-deps.json from the locked upstream source (needs network)
bazel-deps-update:
    python3 -I scripts/update-bazel-deps.py "$(nix eval --raw .#rattle.src)" packages/bazel-deps.json

# Bazel's Rust toolchain, autoPatchelfed, compiles and runs a program in the Nix sandbox
test-bazel-rust-toolchain:
    nix build -L --no-link .#checks.{{ SYSTEM }}.bazel-rust-toolchain

# Offline Bazel analysis of upstream's smoke targets in the Nix sandbox (milestone D)
test-bazel-offline:
    nix build -L --no-link .#checks.{{ SYSTEM }}.bazel-offline

# AnTT built by upstream's Bazel rules offline, then the Bag check with it (~6 min)
test-bazel-antt:
    nix build -L --no-link .#checks.{{ SYSTEM }}.bazel-antt

# The milestones below need the bootstrapped compiler (milestone C, ~3 h
# without a binary cache); each takes ~5 min once it exists.

# Upstream's cat and stack smoke tests, offline in the Nix sandbox
test-rattle-smoke:
    nix build -L --no-link .#checks.{{ SYSTEM }}.rattle-smoke

# A project made with the SDK proves and runs; a false contract is refused
test-sdk-downstream:
    nix build -L --no-link .#checks.{{ SYSTEM }}.sdk-downstream

check: lint test

# ==============================================================================
# CI
# ==============================================================================

# Everything a CI job runs — run before pushing to main
ci: check
