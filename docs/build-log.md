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
