# Updating to a new upstream revision

Upstream has no releases: `flake.nix` pins `anthropics/rattle` to a commit, and everything else follows from that
commit's files. An update is a migration, reviewed as one; record what you ran and saw in [build-log.md](build-log.md).

## Every place to check

The steps below follow this order. The lists are the whole surface; when an update turns up a place they lack, add it.

**Follows upstream by itself.** Nothing to edit; know it, because a failure here means upstream changed shape:

| What                                       | Read from                                             | By                                     |
| ------------------------------------------ | ----------------------------------------------------- | -------------------------------------- |
| Package version                            | the pinned commit's date                              | `flake.nix`                            |
| Rust nightly for Cargo and the bootstrap   | `antt/rust-toolchain.toml`                            | `packages/toolchain.nix`               |
| Rust nightly, edition and flags for Bazel  | the `rust.toolchain(…)` call in `rattle/MODULE.bazel` | `packages/upstream-rust-toolchain.nix` |
| AnTT's crates                              | `antt/Cargo.lock`                                     | `packages/antt.nix`                    |
| The SDK template's lockfile and toolchain  | `rattle/MODULE.bazel.lock`, `rattle/MODULE.bazel`     | `packages/rattle-sdk.nix`              |
| Expected result of the stack smoke test    | `rattle/tests/runner/stack/report.txt`                | `checks/rattle-smoke.nix`              |
| Bazel's version (nixpkgs', not upstream's) | `bazel_9.version`                                     | `packages/bazel.nix`                   |

**Edited by hand on every update**, or checked and left:

| Place                                       | What to do                                                         | If forgotten                                       |
| ------------------------------------------- | ------------------------------------------------------------------ | -------------------------------------------------- |
| `flake.nix`, `rattle-src.url`               | the new commit, then `nix flake lock` (step 2)                     | nothing moves                                      |
| `packages/bazel-deps.json`                  | `just bazel-deps-update` (step 4)                                  | `checks.bazel-offline` fails on a download         |
| `packages/rattle-notices/Cargo.lock`        | the standard library's crates and `compiler_builtins` (step 5)     | `rattle-notices` fails to build                    |
| `packages/rattle-sdk/template/MODULE.bazel` | `rules_rust`'s version, equal to the one in `rattle/MODULE.bazel`  | `checks.sdk-downstream` fails fetching that module |
| `README.md`                                 | the upstream commit, twice: § Status and the language guide's link | silent: readers get the old revision               |
| `README.md` § Without Nix                   | after a release: its name (three times) and the binary's sha256    | silent: the recorded hash is the old binary's      |
| `README.md` § Requirements and § Status     | build times and sizes, if they moved                               | silent                                             |
| `docs/binary-cache.md`                      | after a push: the commit served, path counts and sizes             | silent                                             |
| `docs/build-log.md`                         | a dated entry: what ran, stage times, hashes                       | silent                                             |

`git grep -n OLD_COMMIT_PREFIX` and `git grep -n OLD_VERSION` find what is left. Hits in `build-log.md`,
`implementation-brief.md` and `bazel-offline-deps.md` stay: those record what was true on their date.

**Checks that quote upstream's wording.** A change of phrase upstream turns these red with nothing broken. Read the log,
then update the quote; never delete the assertion:

| Check                               | Quotes                                                                                                              |
| ----------------------------------- | ------------------------------------------------------------------------------------------------------------------- |
| `checks/antt.nix`                   | `axioms: none`                                                                                                      |
| `checks/sdk-downstream.nix`         | three lines of the failed proof's report (`grind_qf`, `max-ensures-as-written`), and `passes its trial` from `.dev` |
| `checks/bazel-offline.nix`          | Bazel's `INFO: Analyzed …` and `Selected …`, and the path line of `tests/outside/MODULE.bazel`                      |
| `packages/bazel-rust-toolchain.nix` | `iso_date` in the BUILD file rules_rust writes                                                                      |

**Not tied to upstream**, updated on their own, one kind per commit:

| Place                               | Note                                                                                                                                                                                                                   |
| ----------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `nixpkgs` in the lock               | the SDK, Bazel, the shells and the linters. Never the compiler; it can move Bazel                                                                                                                                      |
| `nixpkgs-bootstrap`, `rust-overlay` | what the compiler and AnTT are built with: a new bootstrap and cache push. Move them with an upstream update, or alone for a security fix in what they supply (AnTT links its glibc; the compiler links nothing of it) |
| `treefmt-nix` in the lock           | may reformat files; run `just fmt`                                                                                                                                                                                     |
| `.github/workflows/*.yml`           | actions are pinned by commit, with the version in a comment: change both, and compare them with the tag                                                                                                                |
| The comments naming Bazel 9.3.x     | `packages/bazel.nix`, `checks/bazel-offline.nix`, the workarounds table below                                                                                                                                          |

## 1. Read what changed upstream

In a clone of upstream, list the files this flake reads or depends on:

```bash
git diff --stat OLD NEW -- \
  antt/rust-toolchain.toml antt/Cargo.lock \
  rattle/.bazelversion rattle/MODULE.bazel rattle/MODULE.bazel.lock rattle/.bazelrc \
  rattle/bazel/antt_src.bzl rattle/bazel/rules.bzl \
  rattle/bootstrap.sh rattle/bootstrap rattle/reference/stage0 \
  rattle/tests/outside
```

| Upstream file                                    | What it moves here                                                                              |
| ------------------------------------------------ | ----------------------------------------------------------------------------------------------- |
| `antt/rust-toolchain.toml`                       | The Rust nightly (`packages/toolchain.nix` reads it); then step 3                               |
| `antt/Cargo.lock`                                | AnTT's crates: vendored from the lockfile's checksums, no hash to refresh                       |
| `rattle/.bazelversion`                           | Bazel (`packages/bazel.nix` runs nixpkgs' `bazel_9`); a new major needs a new package           |
| `rattle/MODULE.bazel`, `MODULE.bazel.lock`       | Bazel modules and archives: step 4. Its `extra_rustc_flags` must match the toolchain BUILD file |
| `rattle/bazel/antt_src.bzl`                      | The crates Bazel downloads for AnTT: step 4                                                     |
| `bootstrap.sh`, `bootstrap/`, `reference/stage0` | The bootstrap itself: read the diff before the 3-hour build, not after                          |
| `rattle/tests/outside`, `bazel/rules.bzl`        | What a downstream project needs: compare with `packages/rattle-sdk/template`                    |

## 2. Move the pin

Edit the commit in `flake.nix` (`inputs.rattle-src.url`), then:

```bash
nix flake lock          # records the new commit; other inputs stay where they are
```

The package version (`0-unstable-YYYY-MM-DD`) is the commit's date and follows by itself. Update `nixpkgs-bootstrap` and
`rust-overlay` in the same change: the bootstrap runs anyway, so this is when moving them costs nothing extra. For
`nixpkgs-bootstrap`, edit its revision in `flake.nix`; `rust-overlay` needs `nix flake update rust-overlay`, and must be
new enough to know the nightly.

## 3. The Rust toolchain

Nothing to edit. Upstream names its nightly twice, and each side here follows its own copy:

- Cargo and the bootstrap: `packages/toolchain.nix` reads `antt/rust-toolchain.toml`.
- Bazel: `packages/upstream-rust-toolchain.nix` reads the `rust.toolchain(…)` call in `rattle/MODULE.bazel` (the
  nightly, the archives and their sha256s); `packages/bazel-rust-toolchain.nix` fetches those archives, lets rules_rust
  unpack them and write its own BUILD file in an offline `bazel fetch`, and patches the binaries' ELF interpreter for
  NixOS. Upstream's edition and `rustc` flags reach the build unchanged, which matters: AnTT's proof cache tells builds
  apart by their build IDs.

Evaluation fails, naming both, if the two nightlies differ (`upstream names two nightlies: …`): Cargo's AnTT and Bazel's
would then come from different compilers. That is upstream's inconsistency to resolve, not this repository's.

Two things can still need a hand:

- `bazelRustToolchain.repoName`, the canonical name rules_rust gives the generated repository
  (`rules_rust++rust+rust_linux_x86_64__x86_64-unknown-linux-gnu__nightly_tools`), changes if upstream moves rules_rust
  to a version that names it differently, or leaves the nightly channel. `checks.bazel-offline` fails then: it requires
  that exact repository to be the only Rust toolchain selected and to come from the Nix store.
- `autoPatchelfHook` reports any shared library the new release needs that Nix does not provide
  (`… could not be satisfied`), and fails the build; add it to `buildInputs`.

## 4. Bazel's offline inputs

```bash
just bazel-deps-update      # needs network; rewrites packages/bazel-deps.json
git diff --stat packages/bazel-deps.json
```

The generator reads every registry file in upstream's `MODULE.bazel.lock`, every archive and patch those name, the
crates in `antt_src.bzl`, and tinyjson from inside rules_rust, and checks each against the hash it was recorded with. It
refuses mirror lists it cannot pin. Then check that nothing is missing:

```bash
just test-bazel-offline     # analysis of upstream's targets and a downstream root, no network
just test-bazel-antt        # AnTT built by Bazel, offline
```

A new module or archive that the generator does not know about shows up here as a failed download: Bazel is offline.
[bazel-offline-deps.md](bazel-offline-deps.md) explains the cache layout.

## 5. Third-party notices

`packages/rattle-notices.nix` runs upstream's `bootstrap/notices.sh`, which needs the crates inside Rust's own standard
library. `packages/rattle-notices/Cargo.lock` lists them, so it changes with the nightly:

```bash
nix build -L .#rattle-notices    # seconds; no compiler needed
```

`no matching package named …` means the new standard library links a crate or version the lockfile lacks. Take the entry
from `library/Cargo.lock` in `rust-lang/rust` at the nightly's commit (`rustc -vV` prints it); a crate absent there
(`compiler_builtins`) has its checksum in the crates.io index. The script itself fails on a licence it does not know or
a crate without a licence file: read what it names before allowing it.

The texts are installed in `rattle` and `antt`, so every copy carries them. `rattle` is the bootstrap's binary
(`rattle-bootstrap`) plus those files: a change to them costs seconds, not a bootstrap. AnTT links crates the compiler
does not, so `packages/antt.nix` adds every crate of `antt/Cargo.lock`, and fails on one without a licence file.

## 6. Build and check

```bash
nix build -L .#rattle               # the full bootstrap, ~3 h on 32 threads
nix build -L --rebuild .#rattle-bootstrap  # again, compared byte for byte with the first
just test-antt
just test-rattle-smoke
just test-sdk-downstream
```

Then record the stage timings, the executable's hash and anything that changed in `build-log.md`, and the state in
`README.md` § Status.

`just ci` must pass before the merge to `main`; it includes everything above except the rebuild.

## 7. Publish

From `main`, after the merge ([binary-cache.md](binary-cache.md) § Publishing has the commands and what they guard):

1. `just cache-push`, or let the `cache` workflow do it. It ends by comparing the whole closure with the cache.
1. `just release-assets`, then a **draft** release: one per upstream revision.
1. Download the draft into an empty directory and run `sha256sum -c SHA256SUMS`. Then publish it: after that its files
   cannot change.
1. Update the README's release name and hash, and `binary-cache.md`'s figures (§ Every place to check).

## What costs a bootstrap

Three hours, so know it before changing one: upstream's source, `nixpkgs-bootstrap`, `rust-overlay` when it changes the
nightly's derivation, `packages/toolchain.nix` and `packages/rattle-bootstrap.nix`. Nothing else should. To check before
building, compare `nix eval --raw .#rattle-bootstrap.drvPath` before and after the change.

To see whether a new upstream revision builds at all, its script accepts an existing compiler
(`bootstrap.sh path/to/rattle`) and skips AnTT's slow first stage. Not tried here. That run trusts the given compiler,
so publish only the full bootstrap.

## Workarounds and when to drop them

Each is in place for a measured reason (see `build-log.md`); none patches upstream's source beyond shebangs.

| Workaround                                                   | Why                                                                                           | Drop when                                                               |
| ------------------------------------------------------------ | --------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------- |
| `patchShebangs` on upstream's tree                           | Its scripts start with `#!/bin/bash`, absent on NixOS and in the sandbox                      | Upstream uses `#!/usr/bin/env bash` (still absent in the sandbox)       |
| The shebang inside `rattle/bazel/dev.bzl` (SDK only)         | The script of `NAME.dev` is text in a rule, so `patchShebangs` misses its `#!/bin/bash`       | Upstream's rule writes a shebang that works on NixOS and in the sandbox |
| Bazel 9.3.3 for upstream's 9.3.1 (`USE_BAZEL_VERSION`)       | nixpkgs ships 9.3.3; nixpkgs' launcher refuses a mismatched `.bazelversion`                   | nixpkgs and upstream agree                                              |
| `--override_repository=<rules_rust's nightly repository>=…`  | rules_rust's own rustc expects `/lib64/ld-linux-x86-64.so.2`; the Nix one is autoPatchelfed   | rules_rust can run on NixOS unpatched                                   |
| `--spawn_strategy=processwrapper-sandbox` (sandboxed checks) | Bazel's `linux-sandbox` cannot mount `/sys` inside the Nix sandbox                            | Bazel or Nix allows that mount                                          |
| `packages/bazel-tools.nix` (`rattle-smoke` only)             | Bazel's test wrapper starts with `#!/usr/bin/env bash`; the Nix sandbox has no `/usr/bin/env` | Bazel's embedded scripts stop assuming `/usr/bin/env`                   |
| Downstream copy of upstream's `rust.toolchain(…)` call       | rules_rust reads toolchain settings only from the root module                                 | rules_rust takes a dependency's settings for downstream roots           |
| Upstream's lockfile seeds a downstream project               | Without it, Bazel downloads each module's `metadata.json`, which cannot be pinned             | Bazel resolves from the repository cache alone                          |
| SDK copies the repository cache to `~/.cache/rattle-sdk/`    | Bazel 9 locks its repository cache, so a read-only store path fails                           | Bazel can read a cache it cannot write                                  |
