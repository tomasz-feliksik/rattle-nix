# A Bazel repository holding the Nix nightly as rules_rust's toolchain, for
# --override_repository=rust_toolchains=<this>. bin/ and lib/ link into the Nix
# toolchain, so Bazel's globs see the same tree rules_rust would unpack.
{
  runCommand,
  toolchain,
}:
runCommand "rattle-bazel-rust-toolchain" {} ''
  mkdir -p "$out"
  touch "$out/REPO.bazel"
  cp ${./bazel-rust-toolchain/BUILD.bazel} "$out/BUILD.bazel"
  ln -s ${toolchain}/bin "$out/bin"
  ln -s ${toolchain}/lib "$out/lib"
''
