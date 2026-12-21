# A Bazel repository holding the Nix nightly as rules_rust's toolchain, for
# --override_repository=rust_toolchains=<this>. bin/ and lib/ link into the Nix
# toolchain, so Bazel's globs see the same tree rules_rust would unpack.
#
# BUILD.bazel is recorded by hand and names the release; the toolchain follows
# upstream's rust-toolchain.toml by itself. The assertion stops the two from
# drifting apart silently after an upstream bump (docs/updating.md).
{
  lib,
  runCommand,
  toolchain,
}: let
  build = builtins.readFile ./bazel-rust-toolchain/BUILD.bazel;
  # "1.99.0-nightly-2026-08-15"
  parts = builtins.match "([0-9.]+)-nightly-([0-9-]+)" toolchain.version;
  release = builtins.elemAt parts 0;
  date = builtins.elemAt parts 1;
  names = needle: lib.hasInfix needle build;
in
  assert lib.assertMsg (parts != null) "unexpected Rust toolchain version '${toolchain.version}'";
  assert lib.assertMsg (names ''version = "${release}",'' && names ''iso_date = "${date}",'')
  "packages/bazel-rust-toolchain/BUILD.bazel does not name the Nix toolchain's release ${release} (${date}): re-record it (docs/updating.md)";
    runCommand "rattle-bazel-rust-toolchain" {} ''
      mkdir -p "$out"
      touch "$out/REPO.bazel"
      cp ${./bazel-rust-toolchain/BUILD.bazel} "$out/BUILD.bazel"
      ln -s ${toolchain}/bin "$out/bin"
      ln -s ${toolchain}/lib "$out/lib"
    ''
