# Build log

What was actually run, on what, and what came out. An unexecuted check is never recorded as passed.

## 2026-12-21 — milestone A: inputs locked, toolchain checked

Host: NixOS, Nix 2.35.6, `x86_64-linux`.

Locked inputs (`flake.lock`):

| Input        | Revision                                   |
| ------------ | ------------------------------------------ |
| nixpkgs      | `23bf3288d87fd6d46b0f2ef6e7050b770839f5d6` |
| rust-overlay | `eb3ba250edb172dd250eb0665c8e46b39f6a7e8d` |
| treefmt-nix  | `a6b1779a5e91ce6f4533c1dba3317c5f2d71510a` |
| rattle-src   | `3237c1496bb7566637d2bacf51c67d8c984d4e56` |

Observed:

- `nix flake lock` printed 16 warnings `Linkpath can't be converted from UTF-8 to current locale` for symlinks with
  non-ASCII names under `antt/port/cubical/overrides/`. All 16 exist in the fetched store path and resolve; the tree has
  1281 symlinks and none dangle. The warning is libarchive locale noise, not a lost file.
- `nix flake show` evaluates: `packages.toolchain` is `rust-minimal-1.99.0-nightly-2026-08-15`.
- `nix build .#checks.x86_64-linux.toolchain` passes: `rustc 1.99.0-nightly (d453bdd8f 2026-08-14)`, LLVM 23.1.0; the
  musl standard library is present; `rustc --target x86_64-unknown-linux-musl -Clinker=rust-lld` (the flags
  `bootstrap/for-musl.sh` adds) produces a `static-pie linked` executable that runs.
- Mutation check: with the musl target removed from the toolchain the check fails with
  `musl standard library missing from …`; restored, it passes.

Not yet run: anything from milestone B onwards.

## 2026-12-21 — milestone B: standalone AnTT

`packages.antt` → `/nix/store/s1gwrvbxw5na2848qrbbzjmwk6vdcpxh-antt-0-unstable-2026-12-17` (`bin/antt`, `bin/antt-core`,
`share/antt/lib` = std with its `third_party` links dereferenced).

Observed:

- Built with nixpkgs' `buildRustPackage` from `antt/`'s workspace root:
  `cargo build -j 32 --profile release -p antt -p antt-core`, `-C overflow-checks=on` visible on the compiler command
  lines. Upstream's `lto = "fat"` and `codegen-units = 1` make most of the build single-core; kept deliberately. Wall
  time and peak memory were not measured on this run.
- In a fresh directory with only an `antt-project.json` mounting the packaged std, `antt check` admits the README's
  `Bag` example (3 declarations) and all of std (85 modules, 2178 declarations) in about 1 s.
- `antt-core --show bag.total` (slow kernel) re-admits it: "rests on 20 other items … axioms: none", `passed`.
- With `≡ 25`, `antt report` exits 1, verdict `rejected:user`; the only failing declaration is `total`, `TypeMismatch`
  (`Path ℕ 24 25` expected, `Path ℕ 24 24` found).
- `nix build .#checks.x86_64-linux.antt` passes in the sandbox.
- Mutation check: replacing the false postcondition with a broken import still gives verdict `rejected:user` — the
  verdict alone would have passed it — but the check fails on the failing-declaration assertion (`Scope` errors, `total`
  `DependsOnUnadmitted`). Restored, it passes.
- Mathlib at scale: upstream's own `antt/mathlib/tools/run.sh library - WORK` (no Lean needed) with the packaged `antt`
  and `antt-core` on `PATH`, `JOBS=24`, in a user systemd scope capped at 32 GB RAM with no swap:
  `PASSED: 401565 declarations in 11162 modules of the library; each kernel checked 1281234 items`. The library took 264
  s, the whole run 348 s; the closing `antt-core` pass ("the check with no elaborator") exited 0. Axioms used:
  `Prim.Axiom.lem` and `Prim.Axiom.ac`, both declared in upstream's project file. Run by hand, not a flake check: it
  reads 343 MB of sources and needs tens of GB of RAM.
- Determinism on one machine: `nix build --rebuild .#antt` rebuilt AnTT from scratch (832 s) and found the output
  identical to the first build (exit 0, no "may not be deterministic"). The detector was proven able to fail: the same
  command on a derivation writing `date +%N` exits 1 with `output … differs`. This is same-machine evidence only; a
  rebuild on a second machine is still needed before claiming reproducibility.

## 2026-12-21 — milestone D, part 1: Bazel offline (analysis only)

`checks.bazel-offline` passes: in the Nix sandbox, with no network, Bazel 9.3.3 analyses upstream's
`//tests/programs/cat` and `//tests/runner/stack:stack_test` with `--lockfile_mode=error`:
`Analyzed 2 targets (174 packages loaded, 7991 targets configured)`. Nothing is compiled (`--nobuild`), and
`build/rattle` is a placeholder, so this proves the offline inputs, not the SDK.

Observed:

- `scripts/update-bazel-deps.py` wrote `packages/bazel-deps.json`: 262 files (197 registry files, 29 module archives, 20
  registry patches, 15 antt crates, tinyjson), every hash taken from upstream (`MODULE.bazel.lock`, each `source.json`'s
  `integrity`, `antt/Cargo.lock`, rules_rust's `TINYJSON_KWARGS`). All 29 `source.json` files name a single `url`, so
  each canonical ID is that URL.
- Recording run, with network, into an empty repository cache: both targets analysed, using 240 cached files. Compared
  with the list: 6 files fetched but not listed, all rules_rust's own nightly archives (3–141 MB, no canonical-ID
  marker), which the flake replaces; 28 listed but not fetched (15 archives, 13 patches: transitive modules such as
  abseil, googletest, rules_jvm_external that these targets never load). The unused ones are kept so other targets
  resolve too. The recording needed a C compiler on `PATH` (`rules_cc`'s `local_config_cc`); in the sandbox stdenv
  provides it.
- The `rust_toolchains` hub is replaced with `--override_repository` by `packages/bazel-rust-toolchain`: the BUILD file
  rules_rust 0.74.0 generated in the recording run, minus the llvm-tools targets (`llvm_cov`, `llvm_profdata`,
  `llvm_lib` set to `None`: the Nix toolchain has no llvm-tools component, so coverage is unavailable), with upstream's
  `extra_rustc_flags` unchanged, over `bin/` and `lib/` of `packages.toolchain`. Toolchain resolution selects
  `@@rules_rust++rust+rust_toolchains//:rust_toolchain`; the check asserts it.
- `rattle/bazel/*.sh` and the test scripts start with `#!/bin/bash`; the check runs `patchShebangs` on its copy.
- Mutation checks, both red, both restored to green: without `--override_repository`, analysis fails because
  `…x86_64-unknown-linux-gnu__nightly_tools` cannot be fetched; without the `id-<sha256(url)>` markers, Bazel ignores
  the cached `rules_rust-0.74.0.tar.gz` and tries to download it from GitHub — confirming
  [bazel-offline-deps.md](bazel-offline-deps.md) § 4.
- Not yet run: building any target, the SDK, a downstream project.

## 2026-12-21 — milestone D, part 1b: AnTT through Bazel, and a downstream root

`checks.bazel-antt` passes: `packages.antt-bazel` is upstream's `@antt_src//:antt` built by Bazel 9.3.3 offline in the
Nix sandbox with the Nix nightly (267 actions, 308 s, critical path 299 s), and the Bag check from milestone B accepts
the example and refutes `≡ 25` with it. The slow kernel in that check is the Cargo-built `antt-core`, re-admitting what
the Bazel-built `antt` wrote. `checks.bazel-offline` now analyses a downstream root as well.

Observed:

- Interactively, outside Nix, the same build took 283 s with 6 jobs; the output links glibc and gcc's runtime from Nix
  (interpreter and RPATH in the store), and references nothing else. Not bit-compared with `packages.antt`: upstream's
  Bazel flags (`-Copt-level=3`, no LTO) differ from its Cargo release profile.
- Bazel's default action sandbox fails inside the Nix sandbox
  (`linux-sandbox-pid1.cc: "mount /sys": No such file or directory`); `--spawn_strategy=processwrapper-sandbox` builds.
  Without it the check is red, as first observed.
- Downstream root (upstream's `tests/outside`, copied away from the checkout). A recording run with network and no
  changes selected `…x86_64-unknown-linux-gnu__stable_tools//:rust_toolchain`: rules_rust's default stable Rust, without
  upstream's flags, because Rattle's toolchain settings apply only where it is the root module. It also fetched every
  module's `metadata.json` and `bazel_registry.json` (now `{"mirrors": []}`, recorded "not found" in upstream's
  lockfile) — mutable files that cannot be pinned by hash.
- Offline (`unshare -rn` with `lo` up, then the sandbox), the downstream root analyses `//:program` with the Nix
  toolchain selected after three changes: an absolute `local_path_override` path; `bazel_dep` on rules_rust 0.74.0 with
  `use_repo(rust, "rust_toolchains")` plus `--@rules_rust//rust/toolchain/channel=nightly`; upstream's lockfile as a
  seed, with `--lockfile_mode=update`. `--override_repository` refuses a canonical `@@` name.
- Mutation check: without the `use_repo` line the check is red (`no repository visible as '@rust_toolchains'`).
  Restored, green. The selected-toolchain assertion has not itself been seen to fail: offline, any other toolchain fails
  earlier on its download. It stays as a guard for a cache that ever carries those archives.

## 2026-12-21 — milestone C: full bootstrap

`nix build .#rattle` succeeded on the first run: `rc=0`, 10,010 s wall time (build phase 2 h 46 min 38 s) on a Ryzen 9
5950X (32 threads, 125 GiB). Upstream's own check printed `Stages 4 and 5 are equal.` and the derivation's `postFixup`
`cmp` of the installed binary passed.

| Stage                               | Started  | Took       |
| ----------------------------------- | -------- | ---------- |
| 0 — AnTT (Cargo, musl)              | 19:41:42 | 12 min     |
| 1 — reference compiler, run by AnTT | 19:53:47 | 1 h 30 min |
| 2 — first self-build                | 21:23:40 | 51 min     |
| 3                                   | 22:14:36 | 11 min     |
| 4                                   | 22:25:15 | 2 min      |
| 5                                   | 22:27:09 | 1 min      |

Observed:

- Output `/nix/store/fbzbqkcgsy7ga5yngi85xfv17aasf1p0-rattle-0-unstable-2026-12-17`: `bin/rattle`, sha256
  `d1f3a4fe775e090cf5aea9930d5a35e694679372661772f3e90e0321d9f6937f` (matching the hash the bootstrap printed for
  `build/rattle`), 112 MB, static-pie, not stripped. Its closure is itself alone (106.7 MiB). `rattle --help` prints the
  step list and exits 0.
- Stage 1 printed `11 functions aren't compiled, and overflow if they are called`; upstream's README calls this note
  harmless.
- CPU use is low after stage 1's MIR batches: `bootstrap/steps.sh` compiles crates in dependency order, each waiting on
  the previous crate's interface (2–3 processes at a time), and only the optimisation pass fans out to `nproc`.
- Peak memory was not measured. System-wide use was about 82 GiB during stage 1 with other work on the machine.
- Not yet done: a determinism rebuild (`--rebuild`) and a second machine.

## 2026-12-21 — milestone D, part 2: smoke tests, the SDK, a downstream project

Three checks pass in the Nix sandbox with the bootstrapped compiler and no network: `checks.rattle-smoke` (upstream's
`cat` and `stack_test`), `checks.sdk-downstream` (a project made by the SDK proves and runs; a false contract is
refused) and the earlier Bazel checks. `packages.rattle-sdk` and the SDK-backed default shell exist.

Observed:

- Interactively first (`unshare -rn`, Nix repository cache, scratch tree): `//tests/programs/cat` built in 159 s (59
  actions, most of it checking the core and std libraries' proofs); `echo hello | bazel run` printed exactly
  `h e l l o \n` (`od -c`); `stack_test` PASSED.
- In the sandbox, `cat` passed but `stack_test` failed: `execvp(external/bazel_tools/tools/test/test-setup.sh, ...)`: No
  such file or directory. Bazel's test wrapper and `generate-xml.sh` start with `#!/usr/bin/env bash`; NixOS hosts have
  `/usr/bin/env`, the build sandbox does not. Reproduced in 6 s outside Nix by mounting a tmpfs over `/usr` with only
  `/usr/bin/sh` in it. `--experimental_split_xml_generation=false` is gone from Bazel 9 (`Unrecognized option`).
  Overriding `@bazel_tools` with Bazel's own embedded tools, shebangs patched (`packages/bazel-tools.nix`), fixes it:
  the test log then equals upstream's `report.txt` (4 passed, 0 failed), which the check now diffs.
- Mutation checks: expected `cat` output `hullo` → red (`differ: char 2, line 1`); expected report `5 passed` → red
  (`5c5`) although Bazel itself said PASSED. Restored, green.
- SDK design, each point measured: the source tree can stay read-only in the store (a downstream build against a
  `chmod -R a-w` copy succeeded); the repository cache cannot (`ERROR: could not acquire lock on repo contents cache`),
  so the SDK's `bazel` copies it once per SDK into `~/.cache/rattle-sdk/`; `--override_module=rattle=…` works in place
  of `local_path_override`, so a project holds no store path; repeated `--bazelrc` is supported, and the wrapper passes
  `~/.bazelrc` on because `--bazelrc` replaces it.
- Downstream (`checks.sdk-downstream`): `rattle-sdk-init` copies `packages/rattle-sdk/template` (upstream's
  `tests/outside` plus the guide's `max` with its proof, from `tests/programs/separate/a`); `bazel run //:program`
  checks the proofs, builds, and the program exits 0. The false copy (`ensures { result ≡ x }`) fails in its own output
  root with `` `grind_qf`: the goal does not follow ``, naming `max-ensures-as-written` with the counterexample
  `known.args.x = 0`, `known.args.y = 1`.
- Mutation checks: `main` exiting 1 → red at the exit-status assertion, before the false copy is made; a false copy that
  fails for another reason (`result ≡ true`: `` `true` is not a constructor of `ℕ` ``) → red, because the log names no
  `max` obligation. Restored, green.
- In the default shell `bazel --version` failed (`Unknown startup option: '--version'`): Bazel accepts it only as its
  first argument, ahead of the wrapper's `--bazelrc`. The wrapper now passes it straight through; it prints
  `bazel 9.3.3- (@non-git)`.
- `rattle-sdk-init`'s template initially failed to build
  (`install: cannot create regular file … MODULE.bazel.lock: Permission denied`): a copy from the store is read-only
  until `chmod`.
- Not done: upstream's full suite (`bazel test //...`, about 90 min) and `//compiler:proved`, the backend recheck, and
  an SDK user's `bazel test` outside NixOS's `/usr/bin/env` assumption (users on NixOS have it).

## 2026-12-21 — the Rust toolchain, generated

Replaces the hand-recorded `packages/bazel-rust-toolchain/BUILD.bazel` (165 lines, a copy of what rules_rust 0.74.0
generated, pointed at rust-overlay's nightly) and the version/date guard added for it the same day. Prototyped in a
scratch tree first, then built and checked in the Nix sandbox.

- `packages/upstream-rust-toolchain.nix` reads, at evaluation, upstream's `rust.toolchain(…)` call verbatim, its nightly
  (`2026-08-15`) and its six x86-64 Linux archives with upstream's sha256s (`cargo`, `clippy`, `llvm-tools`, `rust-std`,
  `rustc`, `rustfmt`); the recording run had downloaded exactly these, under those hashes.
- `packages/bazel-rust-toolchain.nix`: the archives by `fetchurl`, an offline `bazel fetch` in which rules_rust unpacks
  them and writes its own BUILD file, then `autoPatchelfHook` (`0 dependencies could not be satisfied`). The generated
  BUILD file carries upstream's settings with nothing restated here: version 1.99.0, `iso_date` 2026-08-15, edition
  2024, `extra_rustc_flags` byte-identical, and the LLVM coverage tools the hand copy had dropped. Output 626 MiB,
  closure 868 MiB, besides rust-overlay's toolchain, which Cargo and the bootstrap keep using.
- The override is now
  `--override_repository=rules_rust++rust+rust_linux_x86_64__x86_64-unknown-linux-gnu__nightly_tools` (canonical name,
  no `@@`, accepted by Bazel 9.3.3); the hub `rust_toolchains` is rules_rust's own again. A downstream root carries
  upstream's `rust.toolchain(…)` call instead of `use_repo(rust, "rust_toolchains")`.
- `checks.bazel-rust-toolchain` (new): the generated `rustc` reports `1.99.0-nightly (d453bdd8f 2026-08-14)` and
  compiles, links and runs a program in the sandbox. Mutation: the same toolchain built with `dontAutoPatchelf` → red,
  `bin/rustc: cannot execute: required file not found`. This host has `nix-ld`, so the unpatched binary would run
  outside the sandbox; the sandbox is the honest test.
- `checks.bazel-offline` previously asserted the selected toolchain's name, which is now the same with or without the
  override. It also asserts that `external/<that repository>` is a symlink to the Nix output. Mutation: override
  filtered from the flags and the archives added to the cache, so Bazel builds its own copy → analysis succeeds, the
  expected name is selected, and the check goes red only at the symlink test.
- Evaluation guards in `upstream-rust-toolchain.nix`, each mutated on a two-file copy of upstream: `rust-toolchain.toml`
  a day earlier →
  `upstream names two nightlies: rattle/MODULE.bazel nightly/2026-08-15, antt/rust-toolchain.toml nightly-2026-08-14`;
  `rustc` archive line removed → `no rustc or rust-std archive …`; `use_extension` line reworded →
  `no line '…' in rattle/MODULE.bazel`; a second entry in `versions` → `expected one line matching … found 0`; unchanged
  → `2026-08-15`, 6 archives.
- `checks.bazel-offline`, `bazel-antt`, `rattle-smoke` and `sdk-downstream` all green against the generated toolchain,
  494 s together (stack_test PASSED; the false contract rejected on `max-ensures-as-written`).
- AnTT built by Bazel is byte-identical with either toolchain: `bin/antt` sha256 `5b325222b0c4…`, NAR hash
  `sha256-YTvtk6kbvhp7RCOfyVflU2GsAL8QrkpYWmMxZmBsceY=` for both. The official `.tar.gz` release, patched, and
  rust-overlay's `.tar.xz` of the same release compile identically.
- Found on the way: a downstream project **without** upstream's call still analyses offline with the SDK's `bazel` and
  selects the same repository. rules_rust's default toolchain set includes a nightly
  (`DEFAULT_NIGHTLY_ISO_DATE = "2026-08-20"` in 0.74.0) under the same date-free canonical name, and the override
  replaces that whole repository, BUILD file and flags included. The template keeps the call so that a project names
  Rattle's toolchain with any Bazel, not because the SDK needs it.
- Bazel 9.3.3 refuses an override of an apparent name nothing defines:
  `no repository visible as '@rattle_nix_mutation_unused' from the main repository, but overridden with --override_repository`.
  Whether a stale canonical name fails the same way was not tested; `checks.bazel-offline` covers that case either way.

## 2026-12-22 — publishing prepared: Cachix and release downloads

Everything that needs no account, as `docs/binary-cache.md` describes; the cache, tokens and runner are the owner's.

- `nix-gc` at 00:00 (this machine's schedule) deleted 23,248 unrooted paths, among them `antt`, `rattle-sdk` and every
  check output from the evening. The compiler survived only because the running `--rebuild` held it. Rooted it under
  `.gc-roots/` (gitignored, ignored by markdownlint, which otherwise follows the link into the store), and
  `just cache-push` builds into roots there, so an output cannot vanish between build and push.
- Nix's built-in Linux defaults, all configuration files hidden: `sandbox = true`, and `big-parallel` in
  `system-features`. The README requirement no longer says NixOS.
- `packages.release-assets`: the compiler, upstream's `LICENSE` and `NOTICE`, `SHA256SUMS` and `PROVENANCE.md`. The
  binary's sha256 is `d1f3a4fe…`, the first bootstrap's. `allowedReferences = []` holds (`references: []`); mutation:
  adding nixpkgs' `hello` → `is not allowed to refer to the following paths`. The notes pass markdownlint on their own
  (they become the release text).
- `just cache-push` and `just release-assets` share a guard: a clean tree at a commit some remote branch contains. With
  uncommitted changes: `uncommitted changes: commit and push first`, exit 1. `actions/checkout` fetches a pushed commit
  as `refs/remotes/origin/<branch>` (its `getRefSpec`), so the guard passes in CI.
- `.github/workflows/cache.yml`: `just check-full` then `just cache-push` on a self-hosted runner labelled `rattle-nix`;
  on push to `main` and by hand, never on `pull_request`; skipped unless the repository variable `RATTLE_RUNNER` is
  `true`. `just ci` now depends on `check-full`, the recipe that job runs.
- `just workflow-lint` (actionlint) joins `lint`, with the runner label declared in `.github/actionlint.yaml`. Mutation:
  label undeclared → exit 1; restored → 0.
- What the cache would hold, measured once AnTT and the SDK were rebuilt into roots (12 min): the closures of `rattle`,
  `antt` and `rattle-sdk` are 321 paths; cache.nixos.org serves 50 of them (874 MiB NAR: Bazel's JDK, Python, glibc),
  checked one `nix path-info --store https://cache.nixos.org` per path. A single call with all paths printed nothing: it
  aborts at the first path the store lacks. The other 271 paths are 1.77 GiB of NAR: the Bazel Rust toolchain 829 MiB,
  the SDK tree 666 MiB, the compiler 107 MiB, AnTT 61 MiB, 262 Bazel dependency files about 110 MiB.
- Cachix's documentation (read through Context7): `cachix push` walks the runtime closure and uploads only what the
  cache and its upstreams lack, cache.nixos.org included when configured as an upstream.

## 2026-12-22 — the compiler, rebuilt: deterministic on one machine

- `nix build -L --rebuild --no-link .#rattle`, started 22:31 on 2026-12-21, exit 0 after 12,570 s (build phase 3 h 29
  min). Stages: 0 at 22:31, 1 at 22:45, 2 at 00:55, 3 at 01:47, 4 at 01:57, 5 at 01:59; `Stages 4 and 5 are equal`. The
  bootstrap printed `d1f3a4fe775e090cf5aea9930d5a35e694679372661772f3e90e0321d9f6937f` for `build/rattle`, the first
  build's hash. `--rebuild` compared the whole output with the first build and found no difference. The path is
  `/nix/store/fbzbqkcgsy7ga5yngi85xfv17aasf1p0-rattle-0-unstable-2026-12-17`, NAR
  `sha256-YKBzgdrYj4X3WgUnWwsvCvxV+tXHkW1BnWF6ou64jwc=`, 111,878,464 bytes.
- The detector can fail: a `runCommand` writing 16 bytes of `/dev/urandom`, built then rebuilt with `--rebuild` → exit
  1, `may not be deterministic: output … differs`.
- It ran beside other work (the AnTT and SDK rebuilds, the checks), which made stage 1 slower than the first build's.
- Still not done: a build on a second machine.

## 2026-12-22 — the Cachix cache and its token

- `rattle-nix.cachix.org` created by the owner: public, Cachix-managed signing, cache.nixos.org as upstream. Its API
  serves `rattle-nix.cachix.org-1:sOEoRj4v0NaSBUCUK3UCXZRjPz0RRXQukqbLKu60RQA=`, the key from the cache page;
  priority 41. Empty so far.
- The push token is per-cache, read/write. Its copy of record is `cachix-auth-token` in `nixos-desktop-configurations`
  `secrets/tomasz-secrets.yaml` (branch `feat/htgr-github-runner-rattle-nix`), exported as `CACHIX_AUTH_TOKEN` in
  interactive shells after a switch. `sops set --value-stdin` takes JSON only (a raw value or a trailing newline:
  `Value for --set is not valid JSON`), so the clipboard goes through `jq -Rs`; tested with a throwaway age key.
- GitHub: the token is a secret of the environment `cachix`, which only `main` may deploy to, and `cache.yml` names it.
  It was first set as a repository secret and moved: a repository secret reaches a workflow pushed to, or dispatched on,
  any branch. Copied sops → `gh secret set --env` on stdin, then the repository copy deleted; the repository now holds 0
  secrets. Fork pull requests need approval every time (`all_external_contributors`; it was `first_time_contributors`).
  `main` has no branch protection.
- The runner (drafted, not switched) is not a trusted Nix user: blaszak's `trusted-users` is `root` and `tomasz`, so a
  job there cannot import a forged store path for a later push to sign.

## 2026-12-22 — merged to `main`; the cache is filled

- `feat/antt-standalone` merged into `main` with `--no-ff` as `e59af0e`; its tree, `de08617`, is the one `just ci`
  passed on (451 s; all seven checks built, each output confirmed present afterwards). Hosted CI on `e59af0e`: `check`
  success; `cache` skipped, as intended while `RATTLE_RUNNER` is unset.
- `just cache-push` from this machine at `e59af0e`, the token from sops in the command's environment only: exit 0 in 70
  s, `All done`, and the recipe read each root back from the cache. The log holds no token.
- Checked independently, path by path: the closures of `rattle`, `antt` and `rattle-sdk` are 321 paths, of which
  `rattle-nix.cachix.org` serves 271 and cache.nixos.org the other 50; none missing.
- The signature holds: `nix copy --from https://rattle-nix.cachix.org` of the compiler into a fresh store, trusting only
  the cache's key → exit 0, binary sha256 `d1f3a4fe…`. Mutation: trusting cache.nixos.org's key instead → exit 1,
  `lacks a signature by a trusted key`.

## 2026-12-22 — the first release; `main` protected

- `main` fast-forwarded to `460a856` (the cache docs); hosted CI green. The merged branches `feat/antt-standalone` and
  `docs/cache-live` deleted locally and on GitHub, each first confirmed an ancestor of `main`.
- Ruleset `main: no force-push, no deletion` (id 30200822) on the default branch, rules `non_fast_forward` and
  `deletion`, no bypass actors, so it binds administrators too. Not tested by a force-push, which would rewrite `main`
  if the rule failed; GitHub's `rules/branches/main` lists both rules in force.
- `just release-assets` at `460a856`: `SHA256SUMS` verifies; `PROVENANCE.md` names upstream `3237c149…` and rattle-nix
  `460a8561…`. Release `rattle-0-unstable-2026-12-17` created with `gh release create`, tag on `460a856`, not a draft or
  a prerelease, five assets. Downloaded back with `gh release download` into an empty directory: `sha256sum -c` OK for
  all three, the binary is `static-pie linked`, `--help` exits 0.

## 2026-12-22 — a review of the repository, and what it changed

An independent review (Bazel dependencies regenerated identically, all 321 NAR hashes equal, no secret in the history)
found the gaps below. Each new guard was broken on purpose once.

- **Third-party notices.** The first release and the cached `rattle` lacked the licences of what the compiler links.
  `packages/rattle-notices.nix` runs upstream's `bootstrap/notices.sh` unchanged and offline: 18 crates, Rust's standard
  library, musl, libunwind and the source trees' own notices, 231,970 bytes compressed. `--rebuild` gives the same
  bytes. Without `gimli` in the lockfile: exit 1, ``no matching package named `gimli` found``. The nightly's docs are
  read-only directories of symlinks in the store, which upstream's `cp` cannot fill, so the script sees a writable copy.
- **The SDK's rc file** was written once per SDK tree and could name a deleted toolchain; its cache path was unquoted.
  `checks.sdk-downstream` now starts from a stale rc file and a home directory with a space, and passes. With the old
  wrapper: exit 1, `bad bazel_dep on module 'rattle'` (the stale file was kept). Without the quotes: exit 1,
  `Unrecognized arguments: dir/.cache/…`.
- **`checks.bazel-offline`** claimed to refuse another Rust toolchain but could not: errexit ignores `! grep`. It is an
  `if` now; expecting a different name fails with `another Rust toolchain was selected`.
- **`just cache-verify`** compares every path by hash and signature: 321 paths, 271 from the cache, 50 from
  cache.nixos.org, 8 s. It fails for a wrong key (`UNSIGNED`), for a path not pushed (`MISSING`), and for a cache answer
  altered in transit by a wrapper (`DIFFERS`).
- **The publish guard** accepted any remote-tracking ref, even an invented one (exit 0). It now fetches GitHub's `main`
  and refuses that commit (exit 1).
- **The runner** (not active yet) could have been named by a fork's pull request. The host now refuses such jobs itself;
  see `docs/GITHUB-RUNNER.md` and `checks/github-runner.nix` in `nixos-desktop-configurations`.
- **Not done:** notices inside the `rattle` and `antt` outputs and `NIX_BUILD_CORES` in the bootstrap (both change the
  compiler's hash, so they wait for the next upstream bump); immutable releases, a tag ruleset and stricter Actions
  settings on GitHub; a second machine.
- **The release, completed the same day.** `rattle-0-unstable-2026-12-17` gained
  `rattle-0-unstable-2026-12-17-x86_64-linux-notices.tar.gz`; `SHA256SUMS` and `PROVENANCE.md` were replaced to list it.
  Built at `cf582db`, which `PROVENANCE.md` now names; the tag stays on `460a856`. The binary, `LICENSE` and `NOTICE`
  are byte-identical to the first upload. Downloaded back: `sha256sum -c` OK for all four files.

## 2026-12-22 — the first job on the self-hosted runner

- Branches merged (`c67d73c`), `RATTLE_RUNNER` set, `cache.yml` dispatched: run 51047193173 succeeded. The host's guard
  admitted it, `just check-full` passed in 4 s (everything was built already), nothing needed pushing, and all 322 paths
  matched. The runner registered again afterwards, and the four published outputs are rooted outside its checkout.
- The comparison took 421 s there against 8 s by hand. For a path the queried cache lacks, Nix also asks every cache the
  machine is configured with, two of them on the LAN, which the runner may not reach: 5 s timeouts per miss. The script
  now passes `--option substituters ""`. Measured in a transient unit with the runner's network limits and an empty
  lookup cache; a wrong key and an unpushed path still fail.
- With the fix on `main` (`4342e88`), the runner's `cache-push` step took 9 s, all 322 paths matching.

## 2026-12-22 — GitHub settings tightened

- Applied through the API and read back: ruleset `release tags: no move, no deletion` (id 30214327: `update`,
  `deletion`, `non_fast_forward` on `rattle-*`, no bypass), immutable releases, allowed actions limited to GitHub's own
  and `cachix/install-nix-action@*` with commit pinning required, private vulnerability reporting.
- `rattle-0-unstable-2026-12-17` still reports `isImmutable: false`: it was published before the setting.
- Both workflows run under the new action rules: `check` (run 51050451988, second attempt) and `cache` (51051115069)
  succeeded. The tag ruleset was not tested against the real tag, which a failing rule would have damaged.

## 2026-12-22 — licences inside the packages; what triggers a bootstrap

- Upstream has no new revision: its `main` is still `3237c149`, its only commit.
- `rattle` is now the bootstrap's binary plus 455 licence and notice files. Built in seconds from the existing
  bootstrap; `cmp` finds the binary identical.
- Audit of what the cache serves: only `rattle` and `antt` lacked texts. The Rust toolchain and the SDK tree carry
  theirs, and the crates and modules are upstream's archives, unmodified.
- `nixpkgs-bootstrap` added at the revision `nixpkgs` was locked to: all derivations unchanged. With `nixpkgs`
  overridden to `nixos-26.11` (`1fbe61b5`), `rattle-bootstrap`, `rattle`, `antt`, `rattle-notices` and `toolchain` keep
  their derivations and only `rattle-sdk` changes. Before this change the same override changed the compiler's.
- `antt` with the licences: 745 s beside the bootstrap; every text `NOTICE.md` cites is present. `antt-core` is
  identical to the previous build. `antt` differs only in its 20-byte build ID, which the linker computes while the
  output's own path is still in the binary's RPATH. `checks.antt`, `rattle-smoke`, `sdk-downstream` and `release-assets`
  pass.
- Published from `main` (`c58528b`): both pipelines green; the cache's own copies list 448 licence and notice files in
  `rattle` and 112 in `antt`. The earlier paths without them are still in the cache.
- Third full bootstrap, with `OMP_NUM_THREADS` set from `NIX_BUILD_CORES`: exit 0 after 10,734 s (build phase 2 h 58 min
  39 s), beside other builds. Stages 4 and 5 are equal, and the binary is identical to the published one (`d1f3a4fe…`).
  This machine sets `cores = 0`, no limit, so a lower limit was checked only on `nproc` itself (`OMP_NUM_THREADS=5`
  gives 5), not in a bootstrap.
- A new project from `rattle-sdk-init`: first `bazel run` 164 s, exit 0. With `max` broken, the build fails in 2 s with
  a counterexample.
- `b310d27` published: both pipelines green, the served `rattle` has the binary `d1f3a4fe…`. The owner then deleted from
  Cachix the paths without the full texts: `rattle` `fbzbqkcg`, `antt` `s1gwrvbx`, `rattle-sdk` `il9bzima` and
  `32qd5j91`. All four answer 404. Three helper paths of the old SDK are gone too, though nobody named them. The 322
  paths of the current packages all match, with fresh lookups.
- `verify-cache.sh` had passed on the deleted paths: Nix answered from its lookup cache. It now uses an empty one per
  run. On the deleted roots the old script exits 0 and the new one 1, naming 6 missing paths.

## 2026-12-22 — `.dev` starts on NixOS

- `bazel run //:program.dev`, upstream's quick recheck, failed on NixOS with `/bin/bash: bad interpreter`:
  `rattle/bazel/dev.bzl` writes that shebang from a string, which `patchShebangs` does not see. The SDK now substitutes
  it, and its build fails if upstream changes the line.
- `checks.sdk-downstream` runs `.dev` too. Without the fix it fails on that same error; with it, it passes. No other
  rule in `rattle/` writes `#!/bin/bash`. Only `rattle-sdk` changes; the compiler and AnTT keep their derivations.

## 2026-12-25 — what the first project built on the SDK needed

- A project with direnv failed on `bazel build //...`: `.direnv/flake-inputs` links to Rattle's source tree, and Bazel
  read it as packages of the project. `rattle-sdk-init` now ships a `.bazelignore` naming `.direnv` and `result`.
  `checks.sdk-downstream` links the tree at both places and requires `//...` to name only the project's targets. Without
  the file it fails on `error loading package 'result/rattle/logic/checker/tests'`; with it, it passes.
- The README now says what Nix prints when a flake's `nixConfig` names the cache and the user is not in `trusted-users`.
  Reported from another project, not run again here.
