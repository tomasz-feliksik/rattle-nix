# Updating to a new upstream revision

Upstream has no releases: `flake.nix` pins `anthropics/rattle` to a commit, and everything else follows from that
commit's files. An update is a migration, reviewed as one; record what you ran and saw in [build-log.md](build-log.md).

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

The package version (`0-unstable-YYYY-MM-DD`) is the commit's date and follows by itself. Update `nixpkgs` or
`rust-overlay` in a separate change, unless the new nightly is missing from the locked `rust-overlay`.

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

At the next bump, which rebuilds the compiler anyway, also put the notices inside the `rattle` and `antt` outputs, so
the cache carries them with each path, and pass `NIX_BUILD_CORES` to the bootstrap: today it sizes its own jobs from the
machine's cores and memory and ignores `--cores`.

## 6. Build and check

```bash
nix build -L .#rattle               # the full bootstrap, ~3 h on 32 threads
nix build -L --rebuild .#rattle     # again, compared byte for byte with the first
just test-antt
just test-rattle-smoke
just test-sdk-downstream
```

Then record the stage timings, the executable's hash and anything that changed in `build-log.md`, and the state in
`README.md` § Status.

## Workarounds and when to drop them

Each is in place for a measured reason (see `build-log.md`); none patches upstream's source beyond shebangs.

| Workaround                                                   | Why                                                                                           | Drop when                                                         |
| ------------------------------------------------------------ | --------------------------------------------------------------------------------------------- | ----------------------------------------------------------------- |
| `patchShebangs` on upstream's tree                           | Its scripts start with `#!/bin/bash`, absent on NixOS and in the sandbox                      | Upstream uses `#!/usr/bin/env bash` (still absent in the sandbox) |
| Bazel 9.3.3 for upstream's 9.3.1 (`USE_BAZEL_VERSION`)       | nixpkgs ships 9.3.3; nixpkgs' launcher refuses a mismatched `.bazelversion`                   | nixpkgs and upstream agree                                        |
| `--override_repository=<rules_rust's nightly repository>=…`  | rules_rust's own rustc expects `/lib64/ld-linux-x86-64.so.2`; the Nix one is autoPatchelfed   | rules_rust can run on NixOS unpatched                             |
| `--spawn_strategy=processwrapper-sandbox` (sandboxed checks) | Bazel's `linux-sandbox` cannot mount `/sys` inside the Nix sandbox                            | Bazel or Nix allows that mount                                    |
| `packages/bazel-tools.nix` (`rattle-smoke` only)             | Bazel's test wrapper starts with `#!/usr/bin/env bash`; the Nix sandbox has no `/usr/bin/env` | Bazel's embedded scripts stop assuming `/usr/bin/env`             |
| Downstream copy of upstream's `rust.toolchain(…)` call       | rules_rust reads toolchain settings only from the root module                                 | rules_rust takes a dependency's settings for downstream roots     |
| Upstream's lockfile seeds a downstream project               | Without it, Bazel downloads each module's `metadata.json`, which cannot be pinned             | Bazel resolves from the repository cache alone                    |
| SDK copies the repository cache to `~/.cache/rattle-sdk/`    | Bazel 9 locks its repository cache, so a read-only store path fails                           | Bazel can read a cache it cannot write                            |
