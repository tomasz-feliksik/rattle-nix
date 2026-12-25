# rattle-nix

Unofficial Nix packaging for [Rattle](https://github.com/anthropics/rattle), Anthropic's research-preview systems
language with proofs written in the AnTT proof assistant. This repository is **not affiliated with or endorsed by
Anthropic**. Upstream describes Rattle as an unaudited, unmaintained research preview; the same applies to anything
built from it here.

The goal is a locked flake that builds the Rattle compiler from source through the full upstream bootstrap, packages
standalone AnTT and an SDK, and proves and runs a small external program with network access blocked once the declared
inputs are present. The implementation plan is [docs/implementation-brief.md](docs/implementation-brief.md).

## Status

| Milestone | Output                                                | State                                                                      |
| --------- | ----------------------------------------------------- | -------------------------------------------------------------------------- |
| A         | `packages.x86_64-linux.toolchain`, `checks.toolchain` | Built and passing — see [docs/build-log.md](docs/build-log.md)             |
| B         | `packages.x86_64-linux.antt`, `checks.antt`           | Built; `checks.antt` passing                                               |
| C         | `packages.x86_64-linux.rattle`, `rattle-bootstrap`    | Built; stages 4 and 5 equal (2 h 47 min on 32 threads)                     |
| D         | `packages.x86_64-linux.rattle-sdk`, SDK dev shell     | SDK built; smoke tests, downstream project and false contract pass offline |

Upstream baseline: `anthropics/rattle` at `3237c1496bb7566637d2bacf51c67d8c984d4e56`, pinned in `flake.nix`.

A binary cache serves the compiler, AnTT and the SDK (§ Installation), so nothing needs building. The compiler is also a
plain download, for use without Nix (§ Installation, Without Nix).

## Requirements

- **x86-64 Linux with AVX2.** Upstream supports nothing else, so the flake exposes `x86_64-linux` only. Check with
  `grep -m1 -o avx2 /proc/cpuinfo`.
- **Nix with flakes**, on NixOS or on any other Linux distribution (Nix installs beside the system's own package
  manager), and the build sandbox on. Nix's own Linux defaults turn the sandbox on.
- **The `big-parallel` system feature** for the compiler's derivation. It is in Nix's default `system-features` on
  Linux, so only a configuration that sets that list by hand, or a remote builder, must name it.

Measured on a Ryzen 9 5950X (32 threads, 125 GiB), see [docs/build-log.md](docs/build-log.md):

| Build                          | Time                                                  | Notes                                                                                     |
| ------------------------------ | ----------------------------------------------------- | ----------------------------------------------------------------------------------------- |
| `antt`                         | about 15 min, about 9 GiB                             | Bound by one core during upstream's fat LTO                                               |
| `rattle` (the full bootstrap)  | 2 h 47 min; upstream quotes 4–6 h on 12 cores, 32 GiB | Stage 1 sizes its jobs at 4.3 GB each from available memory; peak memory not yet measured |
| A first SDK build of a project | about 4 min                                           | Checks the core and std libraries' proofs once per output root                            |

The compiler is 112 MB and depends on nothing else in the store. With the binary cache (§ Installation) none of these
builds runs: Nix downloads the results instead.

## Installation

### The binary cache

`rattle-nix.cachix.org` holds `rattle`, `antt` and `rattle-sdk` for the current `main`, so Nix downloads them instead of
spending hours on the bootstrap. Add it once. With `cachix` installed: `cachix use rattle-nix`. Otherwise, in `nix.conf`
(as root, or as a user the Nix daemon trusts):

```text
extra-substituters = https://rattle-nix.cachix.org
extra-trusted-public-keys = rattle-nix.cachix.org-1:sOEoRj4v0NaSBUCUK3UCXZRjPz0RRXQukqbLKu60RQA=
```

A project's flake can name the cache too, in its `nixConfig`, but Nix obeys that only for users in `trusted-users`. For
anyone else it prints `ignoring untrusted substituter 'https://rattle-nix.cachix.org', you are not a trusted user` and
starts building the compiler. If you see that, stop it and add the lines above to the system's `nix.conf`
(`/etc/nix/nix.conf`) as root, then restart the Nix daemon.

On NixOS, the same values in `nix.settings.extra-substituters` and `nix.settings.extra-trusted-public-keys`. The flake
sets no `nixConfig`, so nothing is trusted on your behalf. What you trust by adding the key: § Trust assumptions.

### From GitHub

Build or run straight from GitHub:

```bash
nix build github:tomasz-feliksik/rattle-nix#rattle         # bin/rattle
nix build github:tomasz-feliksik/rattle-nix#antt           # standalone AnTT
nix develop github:tomasz-feliksik/rattle-nix              # the SDK shell
```

### Without Nix

Each [release](https://github.com/tomasz-feliksik/rattle-nix/releases) carries the compiler as one static executable,
with upstream's `LICENSE` and `NOTICE`, the licences of everything linked into it (`…-notices.tar.gz`), `SHA256SUMS`,
and `PROVENANCE.md`, which names the upstream and rattle-nix commits it was built from and the command that rebuilds it.
One release per upstream pin; the first is `rattle-0-unstable-2026-12-17`.

```bash
gh release download rattle-0-unstable-2026-12-17 --repo tomasz-feliksik/rattle-nix
sha256sum -c SHA256SUMS
```

The compiler expects upstream's tree around it: put it at `rattle/build/rattle` in a checkout of the upstream revision
`PROVENANCE.md` names, beside `antt/` and `x86-model/`. This route has not been tested here: every check in this
repository runs under Nix.

`SHA256SUMS` sits beside the binary, so it detects a damaged download, not a replaced one. The hash of the binary in
`rattle-0-unstable-2026-12-17`, recorded in this repository's history:

```text
d1f3a4fe775e090cf5aea9930d5a35e694679372661772f3e90e0321d9f6937f
```

### On NixOS

Add the flake as an input and install a package from it. The compiler and AnTT are built from a nixpkgs of their own
(`nixpkgs-bootstrap`), so they come from the binary cache even if you make this flake's `nixpkgs` follow yours. The SDK
does not: following rebuilds it, which takes minutes. Never make `nixpkgs-bootstrap` follow anything: that rebuilds the
compiler.

```nix
{
  inputs.rattle-nix.url = "github:tomasz-feliksik/rattle-nix";

  outputs = {nixpkgs, rattle-nix, ...}: {
    nixosConfigurations.HOST = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        {environment.systemPackages = [rattle-nix.packages.x86_64-linux.rattle-sdk];}
      ];
    };
  };
}
```

`rattle-sdk` brings `rattle`, the SDK's `bazel` and `rattle-sdk-init`; install `rattle` alone if you need only the
compiler. Bazel's C rules configure a C compiler from `PATH`, so install one beside the SDK (`gcc`) or use the dev
shell. For one project, prefer its own flake whose dev shell is `rattle-nix.devShells.x86_64-linux.default`, which also
sets `RATTLE_SDK` and supplies the C compiler Bazel's rules configure.

## Usage

```bash
nix build .#rattle          # the compiler alone (bin/rattle)
nix build .#antt            # standalone AnTT
nix develop                 # the SDK: rattle, bazel, rattle-sdk-init and $RATTLE_SDK
```

### A Rattle project

```bash
nix develop
rattle-sdk-init hello && cd hello
bazel run //:program        # checks the proofs, builds, runs; exits 0
```

The new project has one function, `max`, with a contract (`src/main.rt`), its definitions in `specs/` and its proof in
`proofs/`. A build fails unless every proof checks. Upstream's
[language guide](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/docs/GUIDE.md)
explains the layout.

The SDK's `bazel` adds its settings through an rc file of its own, so a project holds no Nix store path and needs no
edit when the SDK changes:

- `--override_module=rattle=$RATTLE_SDK/rattle`: the project's `MODULE.bazel` names `rattle` with a bare `bazel_dep`;
- the Rust toolchain: rules_rust's own repository for upstream's nightly, generated offline and patched to run on NixOS,
  and the nightly channel. The template's `MODULE.bazel` also carries upstream's `rust.toolchain(…)` call, because
  rules_rust reads toolchain settings only from the root module: the project then names the same toolchain with any
  Bazel;
- `--repository_cache` pointing at a copy of every module, crate and archive the build fetches, made once per SDK
  version under `~/.cache/rattle-sdk/` (about 110 MB): Bazel locks its cache, so it cannot stay read-only in the store.

With those, a build needs no network. The project starts from upstream's `MODULE.bazel.lock`, without which Bazel would
download registry metadata it cannot verify; commit the lockfile Bazel rewrites.

`$RATTLE_SDK` is the SDK's root: the compiler and the source tree it was built from (`rattle/`, `antt/`, `x86-model/`),
read-only. To work on upstream's own targets, copy all three into a writable directory and run Bazel inside the copy's
`rattle/`.

The Rust toolchain is read from upstream's own `antt/rust-toolchain.toml`, so the nightly date is pinned in one place:
upstream's tree at the locked revision.

## Trust assumptions

- **What the bootstrap shows.** The compiler is built from source in five stages, starting from AnTT, and upstream's
  check that stages 4 and 5 are byte-identical passes. That shows the compiler reproduces itself. It does not show that
  the compiler is correct: the bootstrap itself prints `no theorem covers it`.
- **What everything starts from.** The Rust nightly (rust-overlay's binaries from `static.rust-lang.org`), nixpkgs'
  stdenv, Bazel and its Java runtime, and every Bazel module and crate, each pinned by hash
  (`packages/bazel-deps.json`). Trusting the result means trusting these.
- **What a proof means.** The `rattle` executable checks proofs itself, and it is not verified: it links AnTT and musl
  (upstream's README). Upstream's independent recheck of the backend's proofs with AnTT alone has not been run here.
- **Upstream's own caveat.** Rattle is an unaudited, unmaintained research preview, and this packaging is unofficial.
- **The binary cache.** Its contents are built on the maintainer's machine and signed by Cachix with the cache's key, so
  adding the key means trusting that machine and whoever holds the push token. To check a download rather than trust it,
  `nix build .#rattle --rebuild` builds the compiler again and fails if the result differs from the downloaded copy.
  After each push, `just cache-verify` compares the hash and signature of every path the cache serves with the build on
  that machine. The first push (2026-12-22) was made before publishing was limited to inputs from cache.nixos.org; the
  machine also trusted other caches then.
- **The release.** Releases published after 2026-12-22 are immutable: GitHub refuses changes to their files. The first
  one, `rattle-0-unstable-2026-12-17`, predates that, so the owner's account can still replace its files. The binary's
  hash above, in git history, and a rebuild are the checks that do not depend on the release page.
- **Reproducibility.** On one machine: a second, independent build of the compiler (`nix build --rebuild` on the
  bootstrap, 2026-12-22) produced the same output, byte for byte, and the same binary hash. No second machine has built
  it yet.

## Troubleshooting

| Symptom                                                                  | Cause and fix                                                                                                                                                   |
| ------------------------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `nix develop` starts a 3-hour build                                      | The default shell carries the SDK, so it needs the compiler. `nix develop .#ci` or `.#bootstrap` need none                                                      |
| A Bazel build tries to download something                                | The project has no `MODULE.bazel.lock`: copy `$RATTLE_SDK/template/MODULE.bazel.lock` in. Or it depends on a module the SDK does not carry, which needs network |
| `could not acquire lock on repo contents cache`                          | `--repository_cache` points into the read-only store. Use the SDK's `bazel`, which copies it                                                                    |
| Inside a Nix build: `"mount /sys": No such file or directory`            | Bazel's `linux-sandbox` cannot run in the Nix sandbox: pass `--spawn_strategy=processwrapper-sandbox`                                                           |
| Inside a Nix build: `execvp(…test-setup.sh…): No such file or directory` | Bazel's test wrapper needs `/usr/bin/env`: override `@bazel_tools` with `packages.bazelTools`, as `checks.rattle-smoke` does                                    |
| The bootstrap prints nothing for an hour                                 | Normal during stage 1, upstream says so. So is the note that some functions aren't compiled                                                                     |
| Old directories in `~/.cache/rattle-sdk/`                                | One per SDK version; any not in use can be deleted                                                                                                              |

## Updating

[docs/updating.md](docs/updating.md) is the procedure for moving to a new upstream revision, and lists every workaround
with the reason for it and when it can go.

## Development

Run every command inside a dev shell: `nix develop .#ci --command just <recipe>` needs no compiler.

| Command      | What it does                                                                    |
| ------------ | ------------------------------------------------------------------------------- |
| `just fmt`   | Format everything (`nix fmt`: alejandra, prettier, shfmt)                       |
| `just lint`  | Formatting gate, markdownlint, statix, actionlint, `nix flake check --no-build` |
| `just test`  | Build the checks that are cheap enough for CI                                   |
| `just check` | `lint` + `test` — what hosted CI runs                                           |
| `just ci`    | `check` and every sandboxed check; before pushing to `main`                     |

### What runs where

| Tier                | What                                                                                                         | Where                                               |
| ------------------- | ------------------------------------------------------------------------------------------------------------ | --------------------------------------------------- |
| Evaluation and lint | `just check`: formatting, markdownlint, statix, every output evaluated, the toolchain check                  | GitHub Actions, on pull requests and `main`         |
| Builds              | `antt`, `rattle`, `rattle-sdk`                                                                               | Locally or on a builder you provide                 |
| Proof tests         | `just test-antt`, `test-bazel-offline`, `test-bazel-antt`, `test-rattle-smoke`, `test-sdk-downstream`        | Locally; the last two need the compiler built first |
| All checks, cache   | `just check-full` (every check, compiler included), then `just cache-push`                                   | Self-hosted runner, on `main` only                  |
| Extended, not run   | Upstream's full suite (`bazel test //...`), the compiler's own proofs, the backend recheck, a second machine | —                                                   |

A hosted runner cannot fit the bootstrap, so the hosted CI proves only that everything evaluates and the cheap checks
pass: a green `check` run says nothing about whether the compiler builds. The `cache` workflow is the one that builds
everything, on a self-hosted runner; a push that changes only documentation skips it.

## Security

Report a vulnerability in this packaging privately, through the repository's Security tab (Report a vulnerability). For
Rattle itself, see upstream.

## Licence

Apache-2.0, the same licence as upstream — see [LICENSE](LICENSE). Upstream Rattle and AnTT carry their own `LICENSE`
and `NOTICE` files; those travel with anything redistributed from them. The compiler also links code under other
licences (Rust's standard library, crates, musl, LLVM's libunwind): upstream's own script collects their texts, which
are installed in `share/doc/rattle/notices`, and in `share/doc/antt` for AnTT, and attached to each release.
