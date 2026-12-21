# rattle-nix

Unofficial Nix packaging for [Rattle](https://github.com/anthropics/rattle), Anthropic's research-preview systems
language with proofs written in the AnTT proof assistant. This repository is **not affiliated with or endorsed by
Anthropic**. Upstream describes Rattle as an unaudited, unmaintained research preview; the same applies to anything
built from it here.

The goal is a locked flake that builds the Rattle compiler from source through the full upstream bootstrap, packages
standalone AnTT and an SDK, and proves and runs a small external program with network access blocked once the declared
inputs are present. The implementation plan is [docs/implementation-brief.md](docs/implementation-brief.md).

## Status

| Milestone | Output                                                | State                                                                    |
| --------- | ----------------------------------------------------- | ------------------------------------------------------------------------ |
| A         | `packages.x86_64-linux.toolchain`, `checks.toolchain` | Built and passing — see [docs/build-log.md](docs/build-log.md)           |
| B         | `packages.x86_64-linux.antt`, `checks.antt`           | Built; `checks.antt` passing                                             |
| C         | `packages.x86_64-linux.rattle` (full bootstrap)       | Derivation written; first build running                                  |
| D         | `packages.x86_64-linux.rattle-sdk`, SDK dev shell     | Offline Bazel analysis passing (`checks.bazel-offline`); SDK not started |

Upstream baseline: `anthropics/rattle` at `3237c1496bb7566637d2bacf51c67d8c984d4e56`, pinned in `flake.nix`.

## Requirements

- x86-64 Linux with AVX2 — upstream supports nothing else, so the flake exposes `x86_64-linux` only.
- Nix with flakes enabled.
- For the full bootstrap (milestone C), upstream estimates 4–6 hours on 12 cores with 32 GiB RAM; standalone AnTT about
  15 minutes and 9 GiB. Budget extra Nix store space.

## Usage

```bash
nix flake show                              # what the flake provides
nix develop                                 # pinned Rust nightly (with musl) and GNU userland
nix build .#checks.x86_64-linux.toolchain   # milestone A smoke test
```

The Rust toolchain is read from upstream's own `antt/rust-toolchain.toml`, so the nightly date is pinned in one place:
upstream's tree at the locked revision.

## Development

Run every command inside the dev shell (`direnv allow`, or prefix with `nix develop --command`):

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
