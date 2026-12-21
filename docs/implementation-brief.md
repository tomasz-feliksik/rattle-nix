# Rattle on Nix — implementation brief for the repository agent

**Research snapshot** · 21 December 2026  
**Proposed repository** · `rattle-nix`  
**Initial platform** · `x86_64-linux` with AVX2  
**Upstream baseline** ·
[anthropics/rattle at 3237c149](https://github.com/anthropics/rattle/tree/3237c1496bb7566637d2bacf51c67d8c984d4e56)

## 1. Assignment

Create a dedicated Git repository with a locked Nix flake that builds Anthropic’s Rattle compiler from source and
provides a working environment for writing, proving, building and running Rattle programs. Include standalone AnTT, a
usable SDK, a development shell, a small external example, automated checks and instructions for NixOS users.

Start with the full bootstrap from AnTT. Keep it usable independently of the SDK. The decisive demonstration is a
separate project that successfully proves and runs a program using the packaged environment, with network access blocked
once declared inputs are available.

This is a researched implementation plan. The upstream files were inspected. No Nix derivation was evaluated or built
during the research. Package names, repository layout and snippets below are design proposals. Validate each against the
locked inputs. Record what you actually ran, failures, resource use and outstanding work. Do not mark an unexecuted
check as passed.

### Context and limits

- Rattle combines Rust-like ownership, borrowing, traits and low-level programming with contracts written in AnTT, a
  proof assistant related to Lean and Agda. Callers establish `requires` conditions. Implementations establish `ensures`
  conditions. Verification also covers unsafe operations. Routine obligations can be automatic. Others need tactics or
  written proofs.
- Proofs concern the compiler’s intermediate representation (MIR). A verified backend carries properties to x86-64
  machine code under stated assumptions. The source-to-MIR translation is trusted. The complete compiler executable is
  itself unverified. A proof only covers its specification and assumptions. Resource exhaustion can still abort a
  program.
- Upstream examples include a compiler, a zlib decompressor and a ray tracer. Use a much smaller test for packaging.
  Upstream describes the project as an unaudited, unmaintained research preview. Run trusted examples in isolation. Keep
  upstream licence and notice files with redistributed material.
- The session’s nixpkgs default-branch and PR searches found no matching compiler package or pending packaging PR. No
  community flake was identified. Recheck before duplicating work. Search for `anthropics/rattle` and `AnTT` to avoid
  unrelated packages such as `rattler-build`.
- Longer-term research value includes checking agent-written code against independently reviewed invariants, such as
  conservation of work in a flow model. Business applications and performance benchmarking are outside this repository’s
  initial scope.

## 2. Public interface and repository

| Proposed output                    | Contract                                                                                                              |
| ---------------------------------- | --------------------------------------------------------------------------------------------------------------------- |
| `packages.x86_64-linux.antt`       | Standalone proof assistant and resources for a checked example                                                        |
| `packages.x86_64-linux.rattle`     | Full bootstrap, providing `bin/rattle`                                                                                |
| `packages.x86_64-linux.default`    | Alias of `rattle` so compiler users can avoid Bazel                                                                   |
| `packages.x86_64-linux.rattle-sdk` | Compiler, matching source tree, proof libraries, standard library, Bazel rules, pinned tools and offline dependencies |
| `devShells.x86_64-linux.bootstrap` | Tools for working on the bootstrap without first building Rattle                                                      |
| `devShells.x86_64-linux.default`   | End-user development environment backed by the SDK                                                                    |
| `checks.x86_64-linux.*`            | AnTT check, compiler integrity, proof success and rejection, external project                                         |
| `overlays.default`                 | Optional integration with a consumer’s existing package set                                                           |

Suggested tree, with a separate README for people installing the project.

```text
rattle-nix/
  flake.nix
  flake.lock
  README.md
  packages/
    toolchain.nix
    antt.nix
    rattle.nix
    bazel-deps.nix
    rattle-sdk.nix
  patches/
  examples/hello/
  checks/
    antt.nix
    compiler.nix
    verified-example.nix
    rejected-contract.nix
  docs/
    bootstrap.md
    offline-builds.md
    updating.md
  .gitlab-ci.yml
```

GitLab CI is a suggested fit for the intended workflow. Keep builds runnable locally with standard Nix commands. Do not
depend on a hosted cache or CI credentials for correctness.

## 3. Upstream baseline and machine requirements

Read the
[installation guide](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/README.md)
and
[bootstrap notes](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/bootstrap/README.md)
first. Preserve the complete checkout. The compiler directory expects siblings `antt/` and `x86-model/`. Keep symlinks
intact.

| Input          | Upstream expectation                                                                                                                     | Packaging decision                                                                            |
| -------------- | ---------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------- |
| Hardware       | x86-64 Linux, AVX2                                                                                                                       | Use a compatible local or remote builder. Document the runtime requirement as well.           |
| Rust           | [nightly-2026-08-15](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/antt/rust-toolchain.toml)        | Pin a matching rust-overlay revision and include the musl standard library and rust-lld.      |
| Cargo          | Matching nightly and [AnTT lockfile](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/antt/Cargo.lock) | Vendor all locked crates through Nix. No Git dependencies appeared in the inspected lockfile. |
| Shell tools    | Bash ≥ 4.4, coreutils ≥ 8.31, GNU tools                                                                                                  | Include grep, sed, awk, findutils, xargs, diffutils and a C compiler. Check actual paths.     |
| Bazel          | [9.3.1](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/.bazelversion)                         | Pin the executable for SDK builds. Upstream uses Bazelisk as `bazel`.                         |
| AnTT alone     | About 15 minutes and 9 GiB RAM                                                                                                           | Measure separately from the compiler.                                                         |
| Full compiler  | 4–6 hours on 12 cores with 32 GiB RAM                                                                                                    | Allow long silent periods and record peak memory.                                             |
| Standard use   | 16 GiB RAM, about 10 GB disk                                                                                                             | First proof build can take about 5 minutes on 12 cores.                                       |
| Extended tests | 32 GiB RAM and 100 GB disk                                                                                                               | Upstream estimates about 90 and 45 minutes for its two large suites.                          |

These are upstream estimates. Budget additional Nix store space. Check CPU flags, cgroup memory limits, writable
temporary space and CI timeouts before starting. The script consults `/proc/meminfo`, which can describe the host rather
than the container allocation. Inspect worker selection if memory pressure occurs.

### Reference baseline outside Nix

These commands explain upstream behaviour. Reproduce the inputs declaratively inside Nix. The ordinary derivation should
never run rustup or download from the network.

```bash
git clone https://github.com/anthropics/rattle.git
cd rattle
git checkout 3237c1496bb7566637d2bacf51c67d8c984d4e56
cd rattle
(cd ../antt && rustup target add x86_64-unknown-linux-musl)
./bootstrap.sh
echo hello | bazel run //tests/programs/cat
bazel test //tests/runner/stack:stack_test
```

## 4. Implement the compiler before the SDK

### Milestone A — lock inputs and check the toolchain

Start with these fragments inside the flake. They illustrate the input contract and require output wiring and testing.

```nix
inputs = {
  nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  rust-overlay = {
    url = "github:oxalica/rust-overlay";
    inputs.nixpkgs.follows = "nixpkgs";
  };
  rattle-src = {
    url = "github:anthropics/rattle/3237c1496bb7566637d2bacf51c67d8c984d4e56";
    flake = false;
  };
};
```

```nix
# Inside outputs, with nixpkgs, rust-overlay and rattle-src in scope
system = "x86_64-linux";
pkgs = import nixpkgs {
  inherit system;
  overlays = [ rust-overlay.overlays.default ];
};
toolchain = pkgs.rust-bin.nightly."2026-08-15".minimal.override {
  targets = [ "x86_64-unknown-linux-musl" ];
};
cargoDeps = pkgs.rustPlatform.importCargoLock {
  lockFile = "${rattle-src}/antt/Cargo.lock";
};
```

Commit `flake.lock` and track every local file referenced by the flake. Evaluate with `nix flake show` and
`nix flake check --no-build`. Confirm that `rustc -Vv` matches the selected nightly, that the target library directory
exists and that a tiny Rust program links for musl with the upstream linker settings. Do this before committing hours to
the bootstrap.

### Milestone B — standalone AnTT

Follow
[AnTT’s instructions](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/antt/README.md).
From `antt/`, the upstream build is `cargo build --release -p antt -p antt-core`. Use a matching Rust platform or an
explicit Cargo build with vendoring. Retain the C compiler for mimalloc and upstream overflow checking. Inspect Cargo
outputs before selecting executables to install. Include resources needed to check an upstream example in a fresh
directory.

The standalone package is useful on its own. Stage 0 uses a special musl build with an allocator override. Keep that
stage inside the upstream bootstrap until equivalence has been demonstrated.

### Milestone C — full bootstrap

Use a normal sandboxed `stdenv.mkDerivation` with the full tree, pinned Rust toolchain, GNU utilities and Bash. Follow
[bootstrap.sh](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/bootstrap.sh),
[steps.sh](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/bootstrap/steps.sh)
and
[for-musl.sh](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/bootstrap/for-musl.sh).
Bazel is unnecessary for this phase, although the scripts read Bazel metadata.

| Stage   | What runs                                                                                                                     |
| ------- | ----------------------------------------------------------------------------------------------------------------------------- |
| 0       | Cargo builds AnTT for musl. Scripts generate sources, hashes and mounts.                                                      |
| 1       | AnTT produces the minimal compiler from the reference implementation and a proved backend.                                    |
| 2       | The minimal compiler builds the full compiler. Cargo builds the shared image.                                                 |
| 3       | The new compiler builds a faster development version.                                                                         |
| 4 and 5 | Two O3 builds use a checked-in profile. The script compares both stage directories recursively and installs the final binary. |

Keep upstream’s comparison and SHA-256 log. Stage equality checks self-hosting stability. A separate clean rebuild is
needed to assess reproducibility across builders.

#### Integration details that can break the build

1. **Bash paths.** Several scripts invoke other scripts with `#!/bin/bash`. Running only the entry point with Bash is
   insufficient. Patch necessary interpreters with Nix’s `patchShebangs` or targeted substitutions before building.
   Audit scripts involved in source hashing and keep any patches narrow and documented.
1. **Cargo configuration.** Create writable `HOME` and `CARGO_HOME` under `$TMPDIR`. Place source replacement in
   `$CARGO_HOME/config.toml`. The image build clears the environment with `env -i` but passes through `CARGO_HOME`,
   `HOME`, `PATH` and selected flags. Check that the generated vendor directory contains the required checksum files.
   Test from both Cargo workspaces.
1. **Lockfiles.** Upstream copies the AnTT lockfile, redirects its location, patches mimalloc to
   `bootstrap/image/for-antt` and checks external crate sources and checksums. Allow those local changes. Avoid globally
   forcing `--frozen` or `--locked` on these generated workspaces.
1. **Linking.** Preserve upstream’s `RUSTC_WRAPPER`, `RUSTFLAGS`, musl target and `rust-lld`. Check the wrapper’s host
   build-script handling before introducing a different libc or linker. Preserve the relative links in the generated
   image workspace because Cargo symbol names depend on paths.
1. **Isolation.** Keep the per-build AnTT cache isolated. Preserve the generated logic, compiler and x86 model hashes.
   Avoid sharing writable proof caches between builds. Do not remove upstream checks to work around a hash mismatch.
1. **Installation.** Install `rattle/build/rattle` to `$out/bin/rattle`. Start with `dontStrip = true` and
   `dontPatchELF = true` for this compiler output. Compare the installed executable with the bootstrap binary after
   fixup. Check the ELF interpreter, runtime closure and unexpected references to build directories.

Illustrative phase fragments for a derivation starting at the repository root, assuming `cargoDeps` from milestone A.
Add the interpreter patches, declared inputs, metadata and checks described above.

```nix
configurePhase = ''
  runHook preConfigure
  export HOME="$TMPDIR/home"
  export CARGO_HOME="$TMPDIR/cargo"
  mkdir -p "$HOME" "$CARGO_HOME"
  cat > "$CARGO_HOME/config.toml" <<EOF_CARGO
  [source.crates-io]
  replace-with = "vendored-sources"
  [source.vendored-sources]
  directory = "${cargoDeps}"
  [net]
  offline = true
  EOF_CARGO
  runHook postConfigure
'';

buildPhase = ''
  runHook preBuild
  (cd rattle && bash ./bootstrap.sh)
  runHook postBuild
'';

installPhase = ''
  runHook preInstall
  install -Dm755 rattle/build/rattle "$out/bin/rattle"
  runHook postInstall
'';

dontStrip = true;
dontPatchELF = true;
postFixup = ''
  cmp rattle/build/rattle "$out/bin/rattle"
'';
```

If this fails, inspect the first failing command and the exact Cargo configuration visible to it. Preserve actionable
diagnostics. A development shell with a populated home cache is insufficient evidence of an offline build.

## 5. Milestone D — package the development environment

### Preserve the layout Bazel expects

The
[root BUILD file](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/BUILD.bazel)
declares `build/rattle` as an input to `//:bootstrapped`. Having the executable on PATH alone leaves this target
unresolved. Assemble a matching SDK tree from the same locked source and compiler. Exclude intermediate stage
directories and writable caches.

```text
$out/bin/rattle
$out/share/rattle-sdk/antt/
$out/share/rattle-sdk/x86-model/
$out/share/rattle-sdk/rattle/MODULE.bazel
$out/share/rattle-sdk/rattle/build/rattle
$out/share/rattle-sdk/rattle/{antt,bazel,library,logic,compiler,...}
```

Use a symlink or copy for the compiler and test it inside Bazel’s sandbox. Preserve upstream symlinks. The
[model loader](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/logic/linux/table/model.bzl)
looks beside the real module directory for `x86-model`. A symlink pointing back to an incomplete tree can break
resolution.

Provide a documented wrapper or shell variable such as `RATTLE_SDK` for the SDK root. Keep Bazel output roots,
convenience links, lockfile writes and caches out of the Nix store. Where needed, materialise a writable temporary
workspace preserving all three siblings. For downstream projects follow the
[external module example](https://github.com/anthropics/rattle/tree/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/tests/outside).
Resolve its relative `local_path_override` and review its `.bazelrc`. Generate paths when preparing the workspace. Bazel
will not expand shell variables inside a Starlark string automatically.

### Resolve the second dependency graph

The
[Bazel module](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/MODULE.bazel)
pins these direct dependencies.

| Module       | Version |
| ------------ | ------- |
| rules_cc     | 0.2.18  |
| rules_rust   | 0.74.0  |
| bazel_skylib | 1.9.0   |
| platforms    | 1.1.0   |
| rules_shell  | 0.8.0   |

- Pin Bazel 9.3.1 with a compatible Java runtime. Use Bazelisk only for optional interactive exploration. Verify any
  downloaded executable runs on NixOS.
- Inventory transitive modules, registry metadata, repository rules, Java and C/C++ toolchains, Rust archives and any
  generated lockfiles. The root module controls Rust toolchain registration. Test both upstream and external roots.
- [antt_src.bzl](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/bazel/antt_src.bzl)
  calls `download_and_extract` for crates. Cargo vendoring alone does not populate Bazel’s downloads. Reuse hash-checked
  crate archives through a tested Bazel mechanism or patch this rule to consume declared local inputs while preserving
  checksum validation.
- Evaluate Bazel vendor mode, a pinned repository cache or explicit Nix fetchers. Separate network-capable, hash-checked
  fetching from ordinary builds. Commit dependency hashes and document regeneration. Check for absolute temporary paths
  and nondeterministic cache metadata.
- Make the final proof build run in a network-isolated derivation with a clean home and only declared inputs. Validate
  the external example the same way. A wrapper that fetches missing files on first use is an interim result.

### Proof checks

Use the
[language guide](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/docs/GUIDE.md).
A crate usually keeps `.rt` implementations and contracts in `src/`, definitions in `specs/`, proofs in `proofs/` and
reusable results in `lemmas/`.

1. Run the upstream cat target with the input `hello` and compare stdout exactly, including the newline. Run the
   upstream stack test.
1. Copy the external example into a separate writable project with no parent checkout. Adapt its module configuration,
   run `bazel build //:program` and execute the result. Add a small deterministic contract with a known proof if the
   example lacks one.
1. Make an isolated copy with a well-typed false postcondition. Require proof failure. Assert the error concerns the
   intended obligation. A missing dependency, syntax error or network failure must fail the test harness.
1. Keep verification enabled. Check for unproved modules, unchecked build options and reused proof results. Use fresh
   proof caches for the negative test. Upstream’s `--unproved` mode skips safety guarantees.
1. Where stronger assurance is needed, add the
   [independent backend recheck](https://github.com/anthropics/rattle/tree/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/bootstrap/recheck)
   as a separate expensive job. Never describe a successful bootstrap as proof of the complete compiler.

## 6. CI, caching and maintenance

The following commands describe the public interface to implement. Run them from a clean checkout and include observed
results in the delivery report.

```bash
nix flake show
nix flake check --no-build
nix develop .#bootstrap --command rustc -Vv
nix build -L .#antt
nix build -L .#rattle
nix build -L .#rattle-sdk
nix develop --command bazel --version
nix flake check -L
```

Run evaluation and formatting on every change. Run the full bootstrap on a capable runner for the initial version and
relevant input changes. Cache successful derivations so that SDK-only changes reuse the compiler. Record the input
revisions, Nix version, runner CPU flags, sandbox settings, build duration, maximum memory consumption, store paths and
executable hash. Avoid CI timeouts during silent stages.

For release validation, rebuild the same derivation independently without substituting the final output. Compare
executable hashes and NAR hashes. Investigate differences before claiming reproducibility. Verify a separate machine can
substitute and use the result. A successful `nix build --offline` that merely reuses an existing output proves little.

For a signed binary cache consider Cachix, self-hosted Attic or an S3-backed store. Keep private keys in protected CI
secrets. Document public keys, opt-in configuration and CPU requirements. Avoid publishing results or changing external
services as part of local implementation.

Optional accelerated builds may use `./bootstrap.sh /absolute/path/to/previous/rattle`. Upstream estimates roughly 45
minutes for this route. Pin an independent previous compiler to avoid a dependency cycle. Expose it separately as
`rattle-fast`, document the additional trust assumption and keep the full bootstrap as the default. Building a full seed
and then immediately rebuilding the same revision adds work.

For updates, change the explicit upstream revision, refresh the corresponding lock entry, review toolchain pins and
bootstrap changes, regenerate vendor hashes and rerun both proof tests. Keep patch rationale and removal conditions in
the repository.

## 7. Definition of done

- [ ] A fresh clone evaluates with the committed lockfile and no private inputs.
- [ ] Standalone AnTT checks a real example. The full compiler builds with upstream stage comparison intact.
- [ ] The installed compiler matches the bootstrap result after Nix fixups.
- [ ] The default shell provides pinned tools and a discoverable SDK. No global rustup, Cargo or Bazel setup is
      required.
- [ ] Both upstream smoke tests and a separate downstream project pass with declared offline inputs. The false contract
      fails for the expected reason.
- [ ] The README covers installation, shell use, an external example, NixOS integration, resource needs, trust
      assumptions, troubleshooting and updates.
- [ ] CI distinguishes evaluation, actual builds, proof tests and optional extended suites. State any missing
      reproducibility or cache validation explicitly.
- [ ] Report exact commands, outputs, patches, failures and remaining limitations to the user. If blocked, identify the
      first failing stage and provide a minimal reproducer.

### Further references

- [Project overview and limitations](https://github.com/anthropics/rattle/tree/3237c1496bb7566637d2bacf51c67d8c984d4e56)
- [Nixpkgs manual](https://nixos.org/manual/nixpkgs/unstable/) · Rust packaging, cargoSetupHook and Bazel builders
- [rust-overlay](https://github.com/oxalica/rust-overlay) · dated Rust toolchains and target overrides
- [Bazel vendor mode](https://bazel.build/external/vendor) · check behaviour against the pinned Bazel version
