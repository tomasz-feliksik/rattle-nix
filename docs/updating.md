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

`packages/toolchain.nix` follows `rust-toolchain.toml` with no edit. The Bazel copy of it does not:
`packages/bazel-rust-toolchain/BUILD.bazel` is recorded by hand, and evaluation fails until it names the new release
(`… does not name the Nix toolchain's release …: re-record it`).

To re-record it, let rules_rust generate its own BUILD files once, with network, in a scratch copy of the new tree
(`nix develop .#bootstrap`, which brings a C compiler):

```bash
bazel build --nobuild //tests/programs/cat
ls "$(bazel info output_base)/external/" | grep rust
```

Take the toolchain repository's `BUILD.bazel` (the `…x86_64-unknown-linux-gnu__nightly_tools` one) and the hub's
`toolchain()` registration (from the `rust_toolchains` repository), then reapply the differences the file's header
lists: no `llvm-tools` component, and paths into the Nix toolchain. Keep `extra_rustc_flags` byte-identical to
upstream's `MODULE.bazel`: AnTT's proof cache tells builds apart by their build IDs.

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

## 5. Build and check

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
| `--override_repository=rust_toolchains=…`                    | rules_rust downloads a glibc rustc that cannot run on NixOS, and needs network                | Never, while the build is offline                                 |
| `--spawn_strategy=processwrapper-sandbox` (sandboxed checks) | Bazel's `linux-sandbox` cannot mount `/sys` inside the Nix sandbox                            | Bazel or Nix allows that mount                                    |
| `packages/bazel-tools.nix` (`rattle-smoke` only)             | Bazel's test wrapper starts with `#!/usr/bin/env bash`; the Nix sandbox has no `/usr/bin/env` | Bazel's embedded scripts stop assuming `/usr/bin/env`             |
| Downstream `use_repo(rust, "rust_toolchains")`               | Rattle's toolchain settings apply only where Rattle is the root module                        | Rattle registers its toolchain for downstream roots               |
| Upstream's lockfile seeds a downstream project               | Without it, Bazel downloads each module's `metadata.json`, which cannot be pinned             | Bazel resolves from the repository cache alone                    |
| SDK copies the repository cache to `~/.cache/rattle-sdk/`    | Bazel 9 locks its repository cache, so a read-only store path fails                           | Bazel can read a cache it cannot write                            |
