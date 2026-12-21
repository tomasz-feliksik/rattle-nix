# Milestone D, first gate: with network access blocked (the Nix sandbox) and
# only declared inputs, Bazel 9.3.3 resolves upstream's module graph from the
# repository cache, fetches antt's crates and tinyjson from it, configures the
# C toolchain from stdenv and the Rust toolchain from the Nix nightly, and
# analyses both upstream smoke targets. `--nobuild`: this proves the offline
# inputs, not the compiler — `build/rattle` is a placeholder that analysis
# requires to exist (rattle/BUILD.bazel, //:bootstrapped) and nothing runs.
{
  runCommandCC,
  bash,
  bazel,
  bazelRepositoryCache,
  bazelRustToolchain,
  rattle-src,
}:
runCommandCC "rattle-bazel-offline-analysis" {
  nativeBuildInputs = [bazel bash];
} ''
  export HOME="$TMPDIR/home"
  mkdir -p "$HOME" tree
  cp -r ${rattle-src}/rattle ${rattle-src}/antt ${rattle-src}/x86-model tree/
  chmod -R u+w tree
  # Bazel runs rattle/bazel/*.sh directly; their #!/bin/bash does not exist here.
  patchShebangs --build tree/rattle
  mkdir -p tree/rattle/build
  printf '#!${bash}/bin/bash\necho "placeholder: analysis only" >&2\nexit 1\n' > tree/rattle/build/rattle
  chmod +x tree/rattle/build/rattle

  cp -rL ${bazelRepositoryCache} rc
  chmod -R u+w rc

  cd tree/rattle
  flags=(
    --nobuild
    --lockfile_mode=error
    --repository_cache="$TMPDIR/rc"
    --override_repository=rust_toolchains=${bazelRustToolchain}
    --toolchain_resolution_debug=rust:toolchain_type
  )
  bazel --output_user_root="$TMPDIR/bazel" build "''${flags[@]}" \
    //tests/programs/cat //tests/runner/stack:stack_test 2>&1 | tee "$TMPDIR/analysis.log"
  grep -q 'INFO: Analyzed 2 targets' "$TMPDIR/analysis.log"
  # The Rust toolchain Bazel selected is the overriding Nix one, and only it.
  # Without the override the hub points at rules_rust's downloaded
  # `…_nightly_tools//:rust_toolchain` instead.
  grep -oE 'Selected @@[^ ]+ to run on' "$TMPDIR/analysis.log" | sort -u | tee "$TMPDIR/selected.txt"
  test -s "$TMPDIR/selected.txt"
  ! grep -v '^Selected @@rules_rust++rust+rust_toolchains//:rust_toolchain to run on$' "$TMPDIR/selected.txt"
  bazel --output_user_root="$TMPDIR/bazel" shutdown

  mkdir -p "$out"
  cp "$TMPDIR/analysis.log" "$out/"
''
