# Bazel offline dependencies — research for milestone D

**Research snapshot** · 21 December 2026 · upstream `anthropics/rattle` at `3237c149` · nixpkgs `23bf3288`

This note answers what it takes to run upstream Rattle's Bazel build (`bazel build`/`test`/`run`) inside a Nix sandbox
with network access blocked, from declared, hash-checked inputs only. It is research, not an implementation: no
derivation was written. Every claim is marked **VERIFIED** (seen in a file, or a command was run and its output read) or
**INFERRED** (from documentation or reasoning). Paths below are relative to the upstream tree
`/nix/store/08k27vkcwav24jmwimpk21yfxaf9nxzc-source` unless they start with `/`.

## What was run

All experiments ran in `/tmp/claude-1000/s/069142363805/scratchpad`, with the substituted nixpkgs `bazel_9`
(`/nix/store/hs8k48l4ipwi0ayz00ap3zvkx7g7rlqs-bazel-9.3.3`), at `nice` priority.

1. `curl` of the 29 `source.json` and 168 `MODULE.bazel` registry files named in `rattle/MODULE.bazel.lock`, and of the
   29 module archives and 20 registry patches those `source.json` files name. Every file's SHA-256 matched the lockfile
   or the `source.json` integrity (197/197 registry files, 49/49 archives and patches). VERIFIED.
1. A toy Bazel module, fetched once **with network** (`bazel fetch`, a `local = True` rule calling
   `download_and_extract` on a `file://` tarball). This was not the Rattle build, but Bazel 9 still resolved its
   implicit dependencies from `bcr.bazel.build` — a network fetch the brief's "no `bazel fetch` against the network"
   constraint meant to avoid. Disclosed here; it was used only to read the repository-cache layout.
1. `bazel mod graph --lockfile_mode=error` on a writable copy of upstream `rattle/`, **offline** (`unshare -rn`,
   loopback up), against a repository cache assembled by hand from the `curl`ed files. Three runs; results in § 4.

## 1. Bazel version and Java

- Upstream pins **9.3.1** (`rattle/.bazelversion`, also `rattle/tests/outside/.bazelversion`). VERIFIED.
- The pinned nixpkgs offers `bazel_9` = **9.3.3**, `bazel_8` = 8.7.0, `bazel` = `bazel_7` = 7.6.0, `bazelisk` = 1.31.0
  (`nix eval …#bazel_9.version` etc.). There is no 9.3.1. VERIFIED.
- nixpkgs' `bin/bazel` is Bazel's own launcher script: it reads `.bazelversion` and looks for
  `bazel-<version>-linux-x86_64` beside itself, so in upstream's tree it refuses to run 9.3.3 unless
  `USE_BAZEL_VERSION=9.3.3` is set (launcher lines 110–197; nixpkgs' own examples set `USE_BAZEL_VERSION`). VERIFIED.
- `bazel_9` takes `version ? "9.3.3"` as an argument, but the source hash is fixed inside the file
  (`pkgs/by-name/ba/bazel_9/package.nix`), so 9.3.1 means an `overrideAttrs` of `src` plus a from-source Bazel build
  that has no binary cache. VERIFIED (file); the build time is not measured.
- **The gap is small in practice**: offline resolution of upstream's 9.3.1-written lockfile (`lockFileVersion` 28) under
  9.3.3 with `--lockfile_mode=error` raised no "out of date" error, and a lockfile 9.3.3 writes is also version 28.
  VERIFIED for resolution; a full build under 9.3.3 is not yet proven.
- **Java**: the Bazel server runs on nixpkgs `jdk_headless` 21.0.13.1+2, injected by a system rc file
  (`startup --server_javabase=/nix/store/w1ad…-openjdk-headless-21.0.13.1+2`). Passing `--nosystem_rc` removes it and
  Bazel dies with `FATAL: Could not find system javabase`. VERIFIED. Rattle has no Java targets, so no Java _build_
  toolchain (remote JDK) should be fetched. INFERRED — the recording run in § 4 must confirm it.
- `bazel_9` closure: 916 MB (`nix path-info -S`). VERIFIED.

## 2. External dependency inventory

### Bazel modules

`rattle/MODULE.bazel` has five direct `bazel_dep`s (lines 9–16). The lockfile resolves **29 modules**: those with a
`source.json` entry in `registryFileHashes`. Each archive's URL and SRI integrity come from its `source.json`, whose own
hash is in the lockfile, so every archive is hash-anchored to the committed lockfile. All VERIFIED (§ What was run, item
1).

| Module                  | Version          | Kind       | Archive URL                                                                                               | SHA-256 (prefix)      | Registry patches |
| ----------------------- | ---------------- | ---------- | --------------------------------------------------------------------------------------------------------- | --------------------- | ---------------- |
| `abseil-cpp`            | 20250814.1       | transitive | `https://github.com/abseil/abseil-cpp/releases/download/20250814.1/abseil-cpp-20250814.1.tar.gz`          | `1692f77d1739bacf...` | 0                |
| `apple_support`         | 2.5.2            | transitive | `https://github.com/bazelbuild/apple_support/releases/download/2.5.2/apple_support.2.5.2.tar.gz`          | `ce4fc3e360c151af...` | 1                |
| `bazel_features`        | 1.50.0           | transitive | `https://github.com/bazel-contrib/bazel_features/releases/download/v1.50.0/bazel_features-v1.50.0.tar.gz` | `094367e732ece23f...` | 1                |
| `bazel_skylib`          | 1.9.0            | direct     | `https://github.com/bazelbuild/bazel-skylib/releases/download/1.9.0/bazel-skylib-1.9.0.tar.gz`            | `3b5b49006181f5f8...` | 0                |
| `buildozer`             | 8.5.1            | transitive | `https://github.com/fmeum/buildozer/releases/download/v8.5.1/buildozer-v8.5.1.tar.gz`                     | `bd0786e0f8b6aed8...` | 1                |
| `googletest`            | 1.17.0           | transitive | `https://github.com/google/googletest/releases/download/v1.17.0/googletest-1.17.0.tar.gz`                 | `65fab701d9829d38...` | 0                |
| `jsoncpp`               | 1.9.6            | transitive | `https://github.com/open-source-parsers/jsoncpp/archive/refs/tags/1.9.6.tar.gz`                           | `f93b6dd7ce796b13...` | 1                |
| `nlohmann_json`         | 3.6.1            | transitive | `https://github.com/nlohmann/json/releases/download/v3.6.1/include.zip`                                   | `69cc88207ce91347...` | 2                |
| `package_metadata`      | 0.0.3            | transitive | `https://github.com/bazel-contrib/supply-chain/releases/download/v0.0.3/supply-chain-v0.0.3.tar.gz`       | `0e89367f1cb6d93a...` | 0                |
| `platforms`             | 1.1.0            | direct     | `https://github.com/bazelbuild/platforms/releases/download/1.1.0/platforms-1.1.0.tar.gz`                  | `dbad4a23abcca617...` | 0                |
| `protobuf`              | 33.4             | transitive | `https://github.com/protocolbuffers/protobuf/releases/download/v33.4/protobuf-33.4.bazel.tar.gz`          | `687e98a471973b5c...` | 0                |
| `pybind11_bazel`        | 2.12.0           | transitive | `https://github.com/pybind/pybind11_bazel/releases/download/v2.12.0/pybind11_bazel-2.12.0.zip`            | `a58c25c5fe063a70...` | 0                |
| `re2`                   | 2024-07-02.bcr.1 | transitive | `https://github.com/google/re2/releases/download/2024-07-02/re2-2024-07-02.zip`                           | `a835fe55fbdcd8e8...` | 1                |
| `rules_android`         | 0.1.1            | transitive | `https://github.com/bazelbuild/rules_android/archive/refs/tags/v0.1.1.tar.gz`                             | `6461c1c5744442b3...` | 1                |
| `rules_apple`           | 4.1.0            | transitive | `https://github.com/bazelbuild/rules_apple/releases/download/4.1.0/rules_apple.4.1.0.tar.gz`              | `20152b14d9a420af...` | 1                |
| `rules_cc`              | 0.2.18           | direct     | `https://github.com/bazelbuild/rules_cc/releases/download/0.2.18/rules_cc-0.2.18.tar.gz`                  | `1de5b47721fce0af...` | 1                |
| `rules_java`            | 9.1.0            | transitive | `https://github.com/bazelbuild/rules_java/releases/download/9.1.0/rules_java-9.1.0.tar.gz`                | `4e1a28a25c2efa53...` | 0                |
| `rules_jvm_external`    | 6.7              | transitive | `https://github.com/bazel-contrib/rules_jvm_external/releases/download/6.7/rules_jvm_external-6.7.tar.gz` | `a1e351607f04fed2...` | 0                |
| `rules_kotlin`          | 1.9.6            | transitive | `https://github.com/bazelbuild/rules_kotlin/releases/download/v1.9.6/rules_kotlin-v1.9.6.tar.gz`          | `3b772976fec7bdcd...` | 1                |
| `rules_license`         | 1.0.0            | transitive | `https://github.com/bazelbuild/rules_license/releases/download/1.0.0/rules_license-1.0.0.tar.gz`          | `26d4021f6898e23b...` | 0                |
| `rules_pkg`             | 1.0.1            | transitive | `https://github.com/bazelbuild/rules_pkg/releases/download/1.0.1/rules_pkg-1.0.1.tar.gz`                  | `d20c951960ed77cb...` | 0                |
| `rules_proto`           | 7.1.0            | transitive | `https://github.com/bazelbuild/rules_proto/releases/download/7.1.0/rules_proto-7.1.0.tar.gz`              | `14a225870ab4e918...` | 2                |
| `rules_python`          | 1.7.0            | transitive | `https://github.com/bazel-contrib/rules_python/releases/download/1.7.0/rules_python-1.7.0.tar.gz`         | `f609f341d6e9090b...` | 1                |
| `rules_rust`            | 0.74.0           | direct     | `https://github.com/bazelbuild/rules_rust/releases/download/0.74.0/rules_rust-0.74.0.tar.gz`              | `d8bcc1e111e98270...` | 0                |
| `rules_shell`           | 0.8.0            | direct     | `https://github.com/bazel-contrib/rules_shell/releases/download/v0.8.0/rules_shell-v0.8.0.tar.gz`         | `20721f63908879c0...` | 1                |
| `rules_swift`           | 3.1.2            | transitive | `https://github.com/bazelbuild/rules_swift/releases/download/3.1.2/rules_swift.3.1.2.tar.gz`              | `5eff717c18bb5132...` | 1                |
| `stardoc`               | 0.7.2            | transitive | `https://github.com/bazelbuild/stardoc/releases/download/0.7.2/stardoc-0.7.2.tar.gz`                      | `0e1ed4a98f26e718...` | 0                |
| `swift_argument_parser` | 1.3.1.2          | transitive | `https://github.com/apple/swift-argument-parser/archive/refs/tags/1.3.1.tar.gz`                           | `4d964f874b251abc...` | 2                |
| `zlib`                  | 1.3.1.bcr.5      | transitive | `https://github.com/madler/zlib/releases/download/v1.3.1/zlib-1.3.1.tar.gz`                               | `9a93b2b7dfdac77c...` | 2                |

The 29 archives and 20 patches total about 107 MiB on disk; `rules_rust` alone is 63 MiB. VERIFIED (`du`). Only part of
them is fetched by a build: the offline `mod graph` run asked for 16 of them (§ 4), and a build of
`//tests/programs/cat` probably needs fewer. Which ones is for the recording run to decide, not guesswork.

### Everything else that fetches

| Source                                                               | What it downloads                                                                                                                                                                                                         | Hash recorded where                                                                                         | Evidence                                                                                                                                       |
| -------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------- |
| Registry metadata                                                    | 168 `MODULE.bazel` + 29 `source.json` from `bcr.bazel.build`; `bazel_registry.json` is recorded as `"not found"`                                                                                                          | `registryFileHashes` in `MODULE.bazel.lock`                                                                 | VERIFIED (`MODULE.bazel.lock:3-202`; all 197 refetched and matched)                                                                            |
| Registry patches                                                     | 20 files under `https://bcr.bazel.build/modules/<m>/<v>/patches/`                                                                                                                                                         | `patches` integrity in each `source.json`                                                                   | VERIFIED                                                                                                                                       |
| `antt_src` (`rattle/bazel/antt_src.bzl:86-95`)                       | 15 crates from `https://static.crates.io/crates/<n>/<n>-<v>.crate`: autocfg, cc, find-msvc-tools, itoa, libc, libmimalloc-sys, memchr, mimalloc, num-bigint, num-integer, num-traits, serde_core, serde_json, shlex, zmij | `checksum` in `antt/Cargo.lock` (each name appears once)                                                    | VERIFIED                                                                                                                                       |
| rules_rust `rust` extension, root tag in `rattle/MODULE.bazel:19-47` | `rustc`, `rust-std`, `cargo`, `clippy`, `llvm-tools`, `rustfmt` nightly 2026-08-15 `.tar.gz` from `static.rust-lang.org` (x86_64 and aarch64)                                                                             | `sha256s` in `rattle/MODULE.bazel:31-44`; **not** in the lockfile (extension is reproducible)               | VERIFIED (`rules_rust` `rust/extensions.bzl:157-159`)                                                                                          |
| rules_rust internal extension `i`                                    | `tinyjson-2.5.1.crate`, needed by `process_wrapper` for **every** Rust action                                                                                                                                             | `sha256 = "9ab95735..."` in `rules_rust` `rust/private/repository_utils.bzl:38-44`; **not** in the lockfile | VERIFIED (`util/process_wrapper/BUILD.bazel:26`)                                                                                               |
| rules_rust internal crates `rrra__*`, `rrc__*`, `rust_host_tools`    | rust-analyzer / cargo-toml / crate_universe tooling                                                                                                                                                                       | rules_rust sources                                                                                          | Not used by Rattle's targets: `rust_host_tools` is referenced only from `crate_universe`. VERIFIED (grep); that nothing loads them is INFERRED |
| rules_kotlin extension (in lockfile)                                 | kotlin-compiler 1.9.23 zip, ksp 1.9.23-1.0.20, ktlint 1.3.0, rules_android 0.1.1 zip                                                                                                                                      | `sha256` in `moduleExtensions`                                                                              | VERIFIED (lockfile); whether a Rattle build fetches them is INFERRED to be no                                                                  |
| rules_python `config` extension (in lockfile)                        | 15 `pypi__*` wheels (build, click, pip, setuptools, wheel, ...) from `files.pythonhosted.org`                                                                                                                             | `sha256` in `moduleExtensions`                                                                              | VERIFIED (lockfile); fetched only if a pip tool is used - INFERRED no                                                                          |
| rules_python `uv` extension                                          | nothing (`uv_toolchains_repo` with no download attributes)                                                                                                                                                                | -                                                                                                           | VERIFIED                                                                                                                                       |
| `call_table`, `x86_model` (`rattle/logic/linux/table/model.bzl`)     | nothing: copy files from `../x86-model` (or `$X86_MODEL`) and check them with `sha256sum --check` against checked-in `model.lock` files                                                                                   | the `model.lock` files                                                                                      | VERIFIED (`model.bzl:6-16, 44-71`)                                                                                                             |
| `local_config_cc` (rules_cc `cc_configure`)                          | nothing: runs `gcc` (or `$CC`) found on `PATH`                                                                                                                                                                            | -                                                                                                           | VERIFIED (rules_cc 0.2.18 `unix_cc_configure.bzl:294-332`)                                                                                     |
| `local_config_shell`, `host_platform`                                | nothing: local detection                                                                                                                                                                                                  | -                                                                                                           | INFERRED                                                                                                                                       |
| `bazel_tools` test support (`remote_coverage_tools`)                 | historically fetched by `bazel test` even without coverage                                                                                                                                                                | embedded in the Bazel binary, not in the lockfile                                                           | INFERRED risk - check in the recording run                                                                                                     |

Two of these hashes live outside the lockfile — the Rust toolchain archives and `tinyjson`. **The lockfile alone is
therefore not a complete inventory**, and no inventory built only from it can be trusted without a recording run (§ 4).

## 3. How `antt_src.bzl` gets its crates

- `_antt_src_impl` parses `antt/Cargo.lock` with `_locked` and, for each of the 15 names in `_THIRD_PARTY`, calls
  `rctx.download_and_extract` with `url = "https://static.crates.io/crates/{n}/{n}-{v}.crate"` and
  `sha256 = locked[n]["checksum"]` (`rattle/bazel/antt_src.bzl:86–95`). The checksum source is Cargo.lock's `checksum`,
  which is the SHA-256 of the `.crate` file. VERIFIED.
- The rule is `repository_rule(…, local = True)` (`antt_src.bzl:98`), so it is re-run on every fetch and is **never
  vendored**: "Repository rules with `local` or `configure` set to true are always excluded from vendoring"
  ([vendor docs](https://bazel.build/external/vendor)). VERIFIED (source and docs).
- `download_and_extract` with a `sha256` and no canonical ID is served from the repository cache at
  `content_addressable/sha256/<sha256>/file` without network: the toy run stored a `file://` download exactly there and
  wrote no `id-` file next to it. VERIFIED for the layout; the offline cache hit for this rule specifically is INFERRED
  (the same mechanism did serve registry files offline in § 4).
- **No patch is needed.** The smallest change is zero: put the 15 `.crate` files into the repository cache under their
  Cargo.lock checksums. Checksum validation is preserved twice — Nix's `fetchurl` checks the same SHA-256 before the
  file exists, and Bazel looks it up by that hash.
- **Reuse of Nix-vendored crates**: `rustPlatform.importCargoLock` fetches each crate as
  `fetchurl { name = "crate-${name}-${version}.tar.gz"; url = …; sha256 = checksum; }` and then unpacks it
  (`pkgs/build-support/rust/import-cargo-lock.nix:163–167`, VERIFIED). A fixed-output path depends only on name and
  hash, so a `fetchurl` with the same name and hash is the **same store path** as milestone B's crate download (INFERRED
  from how fixed-output paths are computed). The repository-cache builder can take the raw `.crate` files; it cannot use
  the unpacked vendor directory, because the cache is keyed by the archive's hash.
- If a patch were ever wanted (for example to drop `local = True`), the only candidate is replacing
  `download_and_extract` with `rctx.extract` of a path from an environment variable — which loses Bazel's own hash
  check. Not recommended.

## 4. Which offline mechanism fits Bazel 9.3 in a Nix sandbox

### What the experiments showed

1. Registry files are stored in the repository cache as `content_addressable/sha256/<hash>/file`, with the same hashes
   as `registryFileHashes` (for example `cea3901d…`, abseil's `source.json`). VERIFIED (toy run).
1. Offline, with only the 197 registry files in the cache, `bazel mod graph --lockfile_mode=error` on upstream's tree
   resolved the whole module graph and requested no registry file; it then failed fetching 16 module archives. The
   lockfile was not modified. VERIFIED (run 1). This matches the [lockfile docs](https://bazel.build/external/lockfile):
   "Bazel uses the hashes from the lockfile to look up registry files in the repository cache before downloading them".
1. With the 29 archives and 20 patches **also** in the cache under their SHA-256, Bazel **still** tried to download the
   same 16 archives. VERIFIED (run 2).
1. Adding an empty file `id-<sha256 of the archive URL>` next to each archive made the cache hit: no download, and the
   module graph printed in full. VERIFIED (run 3; the formula was first read off the toy run, where `platforms@1.0.0`'s
   archive had `id-bde864fe…` = `printf %s <url> | sha256sum`). **Registry module archives carry a canonical ID, and a
   hand-built cache must include these markers.**
1. Run 3 still exited non-zero: `mod graph` evaluates every extension, and two non-reproducible ones (`rules_rust`
   `crate_universe` `cu_nr`, `pybind11_bazel` `internal_configure_extension`) are absent from upstream's lockfile, which
   `--lockfile_mode=error` rejects. A build evaluates only the extensions its targets need, so `mod graph` is the wrong
   offline gate. VERIFIED (error text); that builds avoid it is INFERRED.
1. Bazel 9.3.3 crashes (`NullPointerException` in `NetworkMetricsCollector`) in a network namespace whose loopback is
   down; bringing `lo` up fixed it. The Nix sandbox brings loopback up, so this is a note, not a blocker. VERIFIED
   (crash), INFERRED (sandbox).

### The options compared

| Mechanism                                                             | Deterministic?                                                                                                                                                                               | Fixed-output?                                                                   | What breaks                                                                                                                                                                                                                                                |
| --------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `bazel vendor` + `--vendor_dir` (nixpkgs `bazelVendorDepsFOD`)        | Contents are Bazel's extraction of each repo plus `.marker` files; nixpkgs deletes symlinks into `$HOME`, broken symlinks and markers that mention `/nix/store` (`bazelPackage.nix:119-130`) | One opaque FOD; any Bazel, target or dependency change moves its hash           | Skips `local = True` repos, so `antt_src`'s crates still need a cache. Vendors `x86_model`/`call_table`, freezing source-derived files in the FOD. Vendored rustc needs a second autoPatchelf stage (nixpkgs' Rust example does exactly that).             |
| `bazel fetch` into `--repository_cache` (nixpkgs `bazelRepoCacheFOD`) | Content-addressed files plus empty `id-` markers; no absolute paths                                                                                                                          | One opaque FOD running Bazel with network                                       | Fetched set depends on targets and toolchain choice; downloads the 2026-08-15 rustc tarballs it would then not use; one hash for 100+ unrelated files.                                                                                                     |
| `--distdir`                                                           | Yes (plain files)                                                                                                                                                                            | Could be built from per-file fetchers                                           | Lookup is by file basename: every registry file is called `MODULE.bazel` or `source.json`, so it cannot serve registry metadata at all. VERIFIED (names); basename lookup INFERRED from Bazel docs.                                                        |
| **Nix fetchers per file, assembled into a repository cache**          | Yes by construction: names are hashes, `id-` markers are empty files whose names are hashes, nothing else                                                                                    | Each file is its own `fetchurl` FOD; the cache itself is an ordinary derivation | Needs a generated, committed list of URLs and hashes, and a completeness check. Bazel wants the cache writable (nixpkgs: "repo_cache needs to be writeable even in air-gapped builds", `bazelDerivation.nix:27-29`), so copy or `lndir` it into `$TMPDIR`. |

### Recommendation

**Assemble the repository cache from per-file Nix fetchers, and replace the Rust toolchain with the Nix one.** Reasons:

1. Every hash already exists upstream — lockfile, `source.json`, Cargo.lock, `rattle/MODULE.bazel`, rules_rust source —
   so no new trust is introduced, and each file is checked by Nix before Bazel ever sees it.
1. It covers `antt_src` with no patch, which vendor mode cannot.
1. It is reproducible by construction, with no Bazel inside a fixed-output derivation, so there are no marker files, no
   absolute paths and no extraction details in any hash.
1. A dependency bump changes a few lines of a JSON file instead of one opaque hash.
1. Run 3 showed the essential part — offline resolution from such a cache — already works with Bazel 9.3.3.

The **recording run** is what keeps it honest. The regeneration script runs the real targets once with network into an
empty repository cache, outside any derivation, then diffs that cache's hashes against the generated list and fails on
anything missing. It is also the step that settles which of the 29 archives, the kotlin and pypi files and
`remote_coverage_tools` are actually needed.

## 5. Toolchains

### Rust

> **Superseded 2026-12-21.** The hand-written toolchain repository proposed below was built and later replaced:
> rules_rust now generates its own repository offline from upstream's archives, and `autoPatchelfHook` makes the
> binaries run on NixOS; nothing restates upstream's settings. The INFERRED failure of the unpatched rustc below is now
> measured: in the Nix sandbox it stops with `cannot execute: required file not found`
> (`packages/bazel-rust-toolchain.nix`, `docs/build-log.md` § the Rust toolchain, generated). The text below is the
> research as it stood.

- `rattle/MODULE.bazel:19–47` asks rules_rust for nightly 2026-08-15 from `static.rust-lang.org`, edition 2024,
  `extra_rustc_flags = ["-Copt-level=3", "-Clink-arg=-fuse-ld=bfd", "-Clink-arg=-Wl,--build-id=sha1"]`,
  `extra_exec_rustc_flags = ["-Clink-arg=-fuse-ld=bfd"]`, and registers `@rust_toolchains//:all` with
  `dev_dependency = True` (line 51–54). `.bazelrc` sets `--@rules_rust//rust/toolchain/channel=nightly`. VERIFIED.
- rules_rust 0.74.0 takes toolchain tags **only from the root module**, else its own default
  (`toolchains = root.tags.toolchain or rules_rust.tags.toolchain`, `rust/extensions.bzl`), and its own `MODULE.bazel`
  registers `@rust_toolchains//:all` non-dev with `rust.toolchain(edition = "2021")`. A root tag with `versions = []`
  makes rules_rust create an **empty** `rust_toolchains` repository. VERIFIED (rules_rust source).
- The downloaded rustc is a glibc binary expecting `/lib64/ld-linux-x86-64.so.2`, which neither NixOS nor the Nix
  sandbox provides; nixpkgs' own Bazel Rust example only works because it autoPatchelfs the vendored toolchain
  (`examples.nix:110–146`). VERIFIED (nixpkgs); that it fails unpatched here is INFERRED.
- The Nix toolchain is the same release: rust-overlay's `nightly."2026-08-15".rustc` comes from
  `https://static.rust-lang.org/dist/2026-08-15/rustc-nightly-x86_64-unknown-linux-gnu.tar.xz` (the `.tar.xz` of the
  same dist). VERIFIED (`nix eval`).
- **Pointing Bazel at it**: rules_rust's `rust_toolchain` rule takes `rustc`, `rustc_lib`, `rust_doc`, `rust_std` (a
  `rust_stdlib_filegroup`), `cargo`, `clippy_driver`, `rustfmt`, `channel`, `iso_date`, `extra_rustc_flags`,
  `extra_exec_rustc_flags`, `default_edition`, `exec_triple`, `target_triple`, `stdlib_linkflags` and the extension
  strings (`rust/private/toolchain.bzl`). VERIFIED (attribute list). A generated directory with `REPO.bazel` and a
  `BUILD.bazel` declaring those targets over the Nix toolchain's files is enough. INFERRED.
  - **Rattle as root** (upstream smoke tests): `--override_repository=rust_toolchains=<that directory>`. Bazel 9.3.3
    accepts "a canonical name or an apparent name from the point of view of the main repository", and the root has
    `use_repo(rust, "rust_toolchains")`. No `MODULE.bazel` patch, and `@rust_toolchains//:all` is still what gets
    registered. VERIFIED (flag help, `MODULE.bazel:48`); working end to end is INFERRED.
  - **A downstream root**: its generated `MODULE.bazel` declares `rust.toolchain(versions = [])`, adds the Nix toolchain
    directory as a `local_repository` (or `--inject_repository`, which 9.3.3 has) and registers it. INFERRED.
  - The flags above must be copied exactly when Rattle is the root, since antt's proof cache tells builds apart by their
    build IDs (`MODULE.bazel:24`). For a downstream root they matter less: `antt.BUILD.bazel:12–20` repeats them for
    antt's own crates, and `antt_src.bzl:39` adds `-Copt-level=3` for the third-party ones. VERIFIED.
  - A nightly compiler is mandatory, not a preference: `compiler/antt-facade/BUILD.bazel:10` passes `-Zallow-features=`.
    VERIFIED.
- The toolchain derivation needs the host (`x86_64-unknown-linux-gnu`) standard library. `packages/toolchain.nix` uses
  the `minimal` profile, which includes it, plus the musl target. INFERRED from rustup profile semantics.

### C/C++

- rules_cc 0.2.18 autodetects a Unix toolchain: `gcc`, or `$CC`, found on `PATH` (`unix_cc_configure.bzl:332`), with
  `ar`, `ld`, `gcov`, etc. found the same way and `/usr/bin/<tool>` as fallback. The stdenv gcc wrapper on `PATH` in a
  derivation, or `mkShell`'s `stdenv`, satisfies it. VERIFIED (source); working is INFERRED (nixpkgs' C++ example relies
  on the same detection).
- Its `generate_system_module_map.sh` has `#!/usr/bin/env bash`, which the Nix sandbox lacks, but it runs only when the
  compiler is clang (`generate_modulemap = is_clang`, line 603). With gcc it never runs. VERIFIED.
- `local_config_cc` is a configure repository: re-run every build, never cached, never vendored, so it needs no
  dependency entry. It records absolute `/nix/store` include paths in the output base, which is fine outside a
  fixed-output derivation. INFERRED.
- Linking Rust goes through this toolchain (`-fuse-ld=bfd` needs `ld.bfd` from binutils, which stdenv has), and so does
  the `libmimalloc-sys` build script. INFERRED.

### Shell and the action environment

- `rattle/.bazelrc` sets `--incompatible_strict_action_env`. nixpkgs patches Bazel's strict `PATH` from
  `/bin:/usr/bin:/usr/local/bin` to its `defaultShellUtils` — bash, coreutils, diffutils, file, findutils, gawk, grep,
  patch, sed, tar, gzip, python3, unzip, which, zip (`strict_action_env.patch`, `package.nix:66–81`). That covers what
  `rattle/bazel/*.sh` call (`tar`, `sha256sum`, `grep`, `sed`, `mktemp`, `find`, `sort`, `realpath`, `timeout`, `od`).
  VERIFIED.
- **Blocker to fix in the SDK tree**: every Bazel helper in `rattle/bazel/` starts with `#!/bin/bash`, and `antt.bzl`
  runs `check_antt.sh` directly (`ctx.actions.run(executable = …)`). The kernel resolves that shebang, not `PATH`, and
  neither the Nix sandbox nor NixOS has `/bin/bash`. The scripts need `patchShebangs`, kept to the files Bazel executes.
  About 70 test scripts under `rattle/tests/` have the same shebang. VERIFIED (files); the failure itself is INFERRED.
- `.bazelrc` also sets `--sandbox_default_allow_network=false`, which needs network namespaces inside Bazel's
  linux-sandbox inside the Nix sandbox. nixpkgs' Bazel examples run with the linux-sandbox on Linux, so namespaces are
  available there. INFERRED.

## 6. The external example and `//:bootstrapped`

- `rattle/tests/outside/MODULE.bazel` is `bazel_dep(name = "rattle")` plus `local_path_override(path = "../..")`; its
  `.bazelrc` only does `try-import %workspace%/../../user.bazelrc`; its `BUILD.bazel` is a single
  `rattle_binary(name = "program", deps = ["@rattle//library/std"])` over `src/main.rt`. Upstream's own check is only
  `bazel build --nobuild :program` — analysis, no proof and no binary. `.gitignore` excludes `/MODULE.bazel.lock`, so
  upstream ships **no lockfile** for it. VERIFIED.
- `REPO.bazel` lists `tests/outside` in `ignore_directories`, so the example is never part of Rattle's own package
  graph. VERIFIED.
- To run it from a separate writable directory, generate:
  1. `MODULE.bazel` with
     `local_path_override(module_name = "rattle", path = "<absolute SDK path>/share/rattle-sdk/rattle")` — Starlark will
     not expand variables (brief).
  1. A Rust toolchain of its own (§ 5). Rattle's registration is `dev_dependency = True`, and rules_rust reads only the
     root's tags, so without this the downstream root gets rules_rust's **default stable** toolchain downloaded, which
     cannot compile `-Zallow-features=`. This is why upstream's check stops at `--nobuild`. VERIFIED (sources);
     consequence INFERRED.
  1. A `.bazelrc` that repeats what Rattle's own rc sets, since rc files are per workspace: strict action env,
     `--sandbox_default_allow_network=false`, the test timeouts, plus the offline flags (`--repository_cache=…`,
     `--repo_contents_cache=`). The rules_rust `channel=nightly` flag only matters if the toolchain is tagged by
     channel.
  1. **Module resolution without a network.** Offline resolution needs the lockfile hashes to find registry files in the
     cache (§ 4). A downstream root has no lockfile, so either ship one generated for the template `MODULE.bazel` (it
     goes stale the moment a user adds a `bazel_dep`), or serve a local `file://` registry: the same 197 fetched
     registry files laid out as `modules/<m>/<v>/{MODULE.bazel,source.json,patches/*}`, passed with
     `--registry=file://…`, as nixpkgs' Bazel examples do with a full BCR checkout (`examples.nix:15–20`). A `file://`
     registry needs neither network nor lockfile hashes. **Recommended: the local registry for downstream roots**;
     archives still come from the repository cache. INFERRED — whether Bazel also wants `metadata.json` (yanked
     versions) from a `file://` registry is open (§ Open questions).
- Everything the Rattle module computes from its own location keeps working from a read-only store path, as long as the
  three siblings are complete: `antt_src` follows `rattle/antt/lib -> ../../antt/lib` with `realpath`
  (`antt_src.bzl:71`), and `model.bzl` takes `realpath` of `//:MODULE.bazel` and looks for its parent's `x86-model`, or
  `$X86_MODEL` if set (`model.bzl:6–16`). A writable copy of `rattle/` must therefore keep `antt/` and `x86-model/`
  beside **the real `MODULE.bazel`**, wherever `realpath` lands. VERIFIED (source).
- `//:bootstrapped` (`rattle/BUILD.bazel:5–12`) is a genrule copying the **source file** `build/rattle` to `rattle`. It
  is the default of the `//bazel:rattle` label flag (`bazel/BUILD.bazel:9–14`) and is also hard-wired as `_checked_by`
  in `CHECKED_ATTRIBUTES` (`bazel/checked.bzl:10–14`), so `build/rattle` must exist in the SDK's `rattle/` for **any**
  rule analysis, even with `--@rattle//bazel:rattle` pointing elsewhere. A symlink to `$out/bin/rattle` is enough; `cp`
  keeps the executable bit. `//:checked` globs `build/checked/*.tar` with `allow_empty = True`, so the release proof
  tarballs are optional (`--define checked=take` would need them). VERIFIED (source); the symlink inside Bazel's sandbox
  is INFERRED to work because `/nix/store` is visible there.

## Proposed Nix structure

| Piece                         | File (proposal)                     | Kind                                                    | Contents                                                                                                                                                                                                                                                                      |
| ----------------------------- | ----------------------------------- | ------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Dependency list               | `packages/bazel-deps.json`          | committed, generated                                    | `{url, sha256, canonicalId}` per file: 197 registry files, archives and patches from `source.json`, 15 antt crates, `tinyjson`, whatever else the recording run finds. `canonicalId` is the URL for registry module archives.                                                 |
| Regeneration                  | `scripts/update-bazel-deps.sh`      | maintainer tool, needs network, runs outside Nix builds | Builds the list from `MODULE.bazel.lock`, each `source.json`, `antt/Cargo.lock` + `_THIRD_PARTY` and the rules_rust source; then the recording run (section 4) and a diff that fails on anything missing.                                                                     |
| Per-file fetchers             | `packages/bazel-deps.nix`           | many `fetchurl` FODs                                    | Crates use `name = "crate-<n>-<v>.tar.gz"` to share store paths with `importCargoLock`.                                                                                                                                                                                       |
| Repository cache              | same file                           | ordinary derivation                                     | `content_addressable/sha256/<hex>/file` symlinks plus empty `id-<sha256(url)>` markers. Optionally a `registry/` tree from the same files for downstream roots.                                                                                                               |
| Nix Rust toolchain repository | `packages/bazel-rust-toolchain.nix` | ordinary derivation                                     | As built (superseded 2026-12-21): rules_rust's own generated repository for upstream's archives, fetched offline and autoPatchelfed; proposed: a hand-written `BUILD.bazel` over `packages/toolchain.nix`'s output.                                                           |
| Bazel                         | `packages/bazel.nix`                | wrapper                                                 | nixpkgs `bazel_9` 9.3.3 with `USE_BAZEL_VERSION=9.3.3`, or `overrideAttrs` to 9.3.1 if a build proves 9.3.3 unsuitable.                                                                                                                                                       |
| SDK tree                      | `packages/rattle-sdk.nix`           | ordinary derivation                                     | `share/rattle-sdk/{antt,x86-model,rattle}` from `rattle-src`, `rattle/build/rattle -> $rattle/bin/rattle`, shebangs patched only in the scripts Bazel executes, plus an rc fragment with the offline flags and the override above.                                            |
| Smoke tests                   | `checks/bazel-smoke.nix`            | ordinary, sandboxed derivation                          | Writable `rattle/` copy beside store `antt/` and `x86-model/`, writable copy of the cache, `HOME` and output root in `$TMPDIR`, `--lockfile_mode=error`; `echo hello \| bazel run //tests/programs/cat` compared byte for byte; `bazel test //tests/runner/stack:stack_test`. |
| External project              | `checks/external-project.nix`       | ordinary, sandboxed derivation                          | Generated downstream workspace (section 6) with `--registry=file://...`; `bazel build //:program`, run it; a false-postcondition copy must fail on the intended obligation.                                                                                                   |

Nothing in this layout is a fixed-output derivation except the individual `fetchurl`s, so no build step ever has network
access, and no Bazel output ends up inside a hash.

## Open questions and risks

1. **Bazel 9.3.3 instead of 9.3.1.** Resolution under 9.3.3 is verified; a full proof build is not. If anything differs,
   the fallback is a from-source 9.3.1 (`overrideAttrs` of `src`), with no cache and patches that may need rebasing.
1. **The hand-written Rust toolchain** (resolved 2026-12-21 by not writing it: rules_rust generates it). Getting
   `rust_toolchain`'s attributes right (`rustc_lib`, `stdlib_linkflags`, the sysroot, `channel`) is the main
   implementation risk, and a mismatch in flags changes antt's build ID and its proof cache.
1. **Completeness of the inventory.** Two hashes already live outside the lockfile (Rust toolchain archives,
   `tinyjson`); `remote_coverage_tools`, the kotlin and pypi files and the remote JDK are unknowns. Only the recording
   run settles them, and it has to be repeated on every upstream bump.
1. **`--lockfile_mode=error` in builds.** `mod graph` fails it on two extensions missing from upstream's lockfile; a
   build that touches either would fail the same way. Fallback: `--lockfile_mode=update` on the writable copy.
1. **`file://` registry for downstream roots.** Unverified whether Bazel then wants `metadata.json` (yanked-version
   data, mutable upstream, so it cannot be pinned by hash); if so, generate a minimal one rather than fetch it.
1. **Shebang patches and hashes.** Patching scripts changes their bytes. `hash_sources.sh` and `hash_library.sh` hash
   sources and logic files, not the helper scripts, so the compiler's embedded hashes should be unaffected — but
   `tests/prover/BUILD.bazel:40` and `tests/prover/axioms/BUILD.bazel:26` take `hash_library.sh` itself as an input.
   Keep the patch set minimal and let the smoke tests decide.
1. **Bazel sandboxing inside the Nix sandbox.** linux-sandbox and `--sandbox_default_allow_network=false` need
   namespaces; nixpkgs' examples suggest they work, but Rattle's actions are heavier (`cpu:8` execution requirements,
   12-thread proving).
1. **Disk.** Bazel's closure is 916 MB; module archives are about 107 MiB before pruning; the output base of a first
   proof build is upstream's "about 10 GB".
1. **This repository's `.gitignore` hides files named `bazel-*` anywhere.** Its unanchored `bazel-*` (line 8, meant for
   Bazel's convenience links) matches this very file: `git check-ignore -v docs/bazel-offline-deps.md` prints
   `.gitignore:8:bazel-*`, and prettier, which honours `.gitignore`, skips it, so `nix fmt` silently does nothing to it.
   It would equally hide the proposed `packages/bazel-deps.nix`, `packages/bazel-deps.json`, `checks/bazel-smoke.nix`
   and `packages/bazel-rust-toolchain.nix`. Upstream anchors the same pattern as `/bazel-*`
   (`rattle/tests/outside/.gitignore`). VERIFIED. Anchoring it is a one-line change this research did not make.

## Where this differs from the implementation brief

1. The brief says to pin Bazel **9.3.1**; the pinned nixpkgs only has **9.3.3**, and its launcher refuses to run in
   upstream's tree without `USE_BAZEL_VERSION`.
1. The brief proposes patching `antt_src.bzl` to consume local inputs; **no patch is needed** — a repository cache keyed
   by Cargo.lock's checksums serves `download_and_extract` as is.
1. The brief lists vendor mode as a candidate; it **cannot** cover `antt_src` (`local = True` repositories are never
   vendored).
1. The brief does not say that rules_rust's **downloaded toolchain is unusable** in the sandbox (unpatched glibc
   binaries); the plan has to replace it with the Nix nightly, via `--override_repository` for Rattle as root.
1. The brief's "copy the external example, adapt its module configuration, run `bazel build //:program`" understates it:
   upstream only checks `--nobuild`; a downstream root must register a **nightly** Rust toolchain itself and needs a
   lockfile or a local registry to resolve modules offline.
1. The brief mentions shebang patching only for the bootstrap; Bazel's own helper scripts (`rattle/bazel/*.sh`,
   `#!/bin/bash`) need it too, on NixOS as well as in the sandbox.
1. The brief's five direct modules are 29 resolved modules, 197 registry files, 20 registry patches, 15 crates, the Rust
   toolchain archives and `tinyjson` — two of which the lockfile does not record.
