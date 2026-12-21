# The Rust toolchain AnTT and the bootstrap are built with.
#
# The channel, profile and components come from upstream's own
# antt/rust-toolchain.toml, so the nightly date has exactly one home and an
# upstream bump moves it here too. The musl target is the one thing that file
# cannot say: upstream adds it with `rustup target add` (rattle/README.md), and
# bootstrap/for-musl.sh builds everything — build scripts included — for musl,
# linked with the rust-lld that ships inside rustc's sysroot.
{
  lib,
  rust-bin,
  rattle-src,
}: let
  spec = (builtins.fromTOML (builtins.readFile "${rattle-src}/antt/rust-toolchain.toml")).toolchain;
  date = lib.removePrefix "nightly-" spec.channel;
in
  assert lib.assertMsg (lib.hasPrefix "nightly-" spec.channel)
  "rattle-nix expects a dated nightly in antt/rust-toolchain.toml, found '${spec.channel}'";
    rust-bin.nightly.${date}.${spec.profile}.override {
      extensions = spec.components or [];
      targets = ["x86_64-unknown-linux-musl"];
    }
