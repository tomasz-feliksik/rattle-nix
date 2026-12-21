# rattle-nix

Unofficial Nix flake packaging Anthropic's Rattle compiler, AnTT and an SDK. The plan is `docs/implementation-brief.md`;
what has actually been run is `docs/build-log.md` — append to it, never mark an unexecuted check as passed.

## Commands

Inside `nix develop .#ci --command …`: `just fmt`, `just lint`, `just test`, `just check` (what CI runs), `just ci`
before pushing to `main`. The default shell carries the SDK and so needs the compiler (milestone C) built first.

## Layout

| Path                     | Holds                                                               |
| ------------------------ | ------------------------------------------------------------------- |
| `flake.nix`              | Inputs, the single `x86_64-linux` package set, outputs, shell tiers |
| `packages/toolchain.nix` | Rust nightly read from upstream `antt/rust-toolchain.toml` + musl   |
| `packages/rattle-sdk*`   | The SDK: compiler, source tree, `bazel` wrapper, project template   |
| `packages/bazel-*.nix`   | Offline Bazel: repository cache, Rust toolchain, workspace, tools   |
| `packages/upstream-*`    | What upstream's `MODULE.bazel` says about Rust, read at evaluation  |
| `checks/`                | One file per check; exposed as `checks.x86_64-linux.<name>`         |
| `treefmt.nix`            | `nix fmt` configuration                                             |
| `.github/workflows/`     | CI: evaluation, lint and cheap checks only                          |

## Decisions that differ from the house defaults

- **No `nix-lib` input** (2026-12-21): this repository is public on GitHub and `nix-lib` is private, so a fresh clone
  could not evaluate. Formatter is `treefmt-nix` directly; shells are plain `mkShell`.
- **GitHub Actions, not GitLab CI** (2026-12-21), and evaluation/lint/cheap checks only: the bootstrap needs 4–6 h on 12
  cores / 32 GiB, beyond hosted runners. The brief's `.gitlab-ci.yml` suggestion is superseded.
- **No beads tracker** (2026-12-21): milestone state lives in `README.md` § Status and `docs/build-log.md`.

## Constraints from the brief

- Never run rustup or touch the network inside a derivation; every input is declared and hashed.
- Do not remove upstream checks (stage comparison, hash logs) to work around a mismatch.
- Preserve the full upstream checkout and its symlinks; the compiler expects sibling `antt/` and `x86-model/`.
