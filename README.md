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
| C         | `packages.x86_64-linux.rattle` (full bootstrap)       | Built; stages 4 and 5 equal (2 h 47 min on 32 threads)                     |
| D         | `packages.x86_64-linux.rattle-sdk`, SDK dev shell     | SDK built; smoke tests, downstream project and false contract pass offline |

Upstream baseline: `anthropics/rattle` at `3237c1496bb7566637d2bacf51c67d8c984d4e56`, pinned in `flake.nix`.

## Requirements

- x86-64 Linux with AVX2 — upstream supports nothing else, so the flake exposes `x86_64-linux` only.
- Nix with flakes enabled.
- For the full bootstrap (milestone C), upstream estimates 4–6 hours on 12 cores with 32 GiB RAM; standalone AnTT about
  15 minutes and 9 GiB. Budget extra Nix store space.

## Usage

```bash
nix build .#rattle          # the compiler alone (bin/rattle)
nix build .#antt            # standalone AnTT
nix develop                 # the SDK: rattle, bazel, rattle-sdk-init and $RATTLE_SDK
```

Without a binary cache, the first two commands that need the compiler build it from source (about 3 hours on 32 threads;
see Requirements).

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
- the Rust toolchain from Nix and the nightly channel (the project's `MODULE.bazel` keeps the `use_repo` line that makes
  this possible);
- `--repository_cache` pointing at a copy of every module, crate and archive the build fetches, made once per SDK
  version under `~/.cache/rattle-sdk/` (about 110 MB): Bazel locks its cache, so it cannot stay read-only in the store.

With those, a build needs no network. The project starts from upstream's `MODULE.bazel.lock`, without which Bazel would
download registry metadata it cannot verify; commit the lockfile Bazel rewrites.

`$RATTLE_SDK` is the SDK's root: the compiler and the source tree it was built from (`rattle/`, `antt/`, `x86-model/`),
read-only. To work on upstream's own targets, copy all three into a writable directory and run Bazel inside the copy's
`rattle/`.

The Rust toolchain is read from upstream's own `antt/rust-toolchain.toml`, so the nightly date is pinned in one place:
upstream's tree at the locked revision.

## Development

Run every command inside a dev shell: `nix develop .#ci --command just <recipe>` needs no compiler. The default shell
(and `.envrc`) carries the SDK, so entering it builds the compiler first if no cache has it.

| Command      | What it does                                                        |
| ------------ | ------------------------------------------------------------------- |
| `just fmt`   | Format everything (`nix fmt`: alejandra, prettier, shfmt)           |
| `just lint`  | Formatting gate, markdownlint, statix, `nix flake check --no-build` |
| `just test`  | Build the checks that are cheap enough for CI                       |
| `just check` | `lint` + `test` — what CI runs                                      |

CI (GitHub Actions) runs `just check` only. The bootstrap does not fit a hosted runner, so full builds run locally or on
a builder you provide.

## Licence

Apache-2.0, the same licence as upstream — see [LICENSE](LICENSE). Upstream Rattle and AnTT carry their own `LICENSE`
and `NOTICE` files; those travel with anything redistributed from them.
