# Milestone D, first gate: with network access blocked (the Nix sandbox) and
# only declared inputs, Bazel 9.3.3 resolves the module graph from the
# repository cache, fetches antt's crates and tinyjson from it, configures the
# C toolchain from stdenv and the Rust toolchain from upstream's nightly, and
# analyses targets from two roots with the toolchain repository from
# packages/bazel-rust-toolchain.nix:
#
# 1. Upstream's own module: //tests/programs/cat and
#    //tests/runner/stack:stack_test, with its lockfile as written.
# 1. A downstream module: tests/outside copied away from the checkout, as a
#    user's project would be (packages/bazel-workspace.nix has the details).
#
# `--nobuild`: this proves the offline inputs, not the compiler — build/rattle
# is a placeholder and nothing runs.
{
  runCommandCC,
  bazel,
  bazelWorkspace,
  bazelRustToolchain,
  rattle-src,
  upstreamRustToolchain,
}:
runCommandCC "rattle-bazel-offline-analysis" {
  nativeBuildInputs = [bazel];
} ''
  ${bazelWorkspace {}}
  tree="$PWD/tree/rattle"
  bazel_flags+=(--nobuild --toolchain_resolution_debug=rust:toolchain_type)

  # selected_nix_toolchain LOG OUTPUT_BASE: the analysis succeeded, the only
  # Rust toolchain selected is the nightly one rules_rust generates, and Bazel
  # took that repository from the Nix store rather than from its own fetch.
  # The selected name is the same either way, so the second half is what
  # proves the override: an overridden repository is a symlink to its path.
  selected_nix_toolchain() {
    grep -q 'INFO: Analyzed' "$1"
    grep -oE 'Selected @@[^ ]+ to run on' "$1" | sort -u | tee "$1.selected"
    test -s "$1.selected"
    # An `if`: bash's errexit ignores a failing `! command`.
    if grep -v '^Selected @@${bazelRustToolchain.repoName}//:rust_toolchain to run on$' "$1.selected"; then
      echo "another Rust toolchain was selected" >&2
      return 1
    fi
    test "$(readlink "$2/external/${bazelRustToolchain.repoName}")" = ${bazelRustToolchain}
  }

  (
    cd "$tree"
    bazel --output_user_root="$TMPDIR/bazel" build "''${bazel_flags[@]}" --lockfile_mode=error \
      //tests/programs/cat //tests/runner/stack:stack_test 2>&1 | tee "$TMPDIR/upstream.log"
    bazel --output_user_root="$TMPDIR/bazel" info output_base > "$TMPDIR/upstream.base"
    bazel --output_user_root="$TMPDIR/bazel" shutdown
  )
  grep -q 'INFO: Analyzed 2 targets' "$TMPDIR/upstream.log"
  selected_nix_toolchain "$TMPDIR/upstream.log" "$(cat "$TMPDIR/upstream.base")"

  # The downstream root. Three adaptations, each measured necessary:
  # - local_path_override's relative "../.." becomes the workspace's path;
  # - rules_rust reads toolchain settings only from the root module, so the
  #   downstream root carries upstream's rust.toolchain call verbatim
  #   (packages/upstream-rust-toolchain.nix), as the SDK template does, and
  #   selects the nightly channel as upstream's .bazelrc does;
  # - with no lockfile Bazel downloads every module's metadata.json, which
  #   changes with each release and cannot be pinned; upstream's lockfile
  #   seeds it (--lockfile_mode=update then rewrites it offline).
  cp -r ${rattle-src}/rattle/tests/outside downstream
  chmod -R u+w downstream
  sed -i "s|path = \"\.\./\.\.\",.*|path = \"$tree\",|" downstream/MODULE.bazel
  grep -q "path = \"$tree\"," downstream/MODULE.bazel
  printf '\nbazel_dep(name = "rules_rust", version = "0.74.0")\n\n' >> downstream/MODULE.bazel
  cat ${builtins.toFile "rust-toolchain.bazel" upstreamRustToolchain.block} >> downstream/MODULE.bazel
  install -m 644 ${rattle-src}/rattle/MODULE.bazel.lock downstream/MODULE.bazel.lock
  (
    cd downstream
    bazel --output_user_root="$TMPDIR/bazel-downstream" build "''${bazel_flags[@]}" \
      --lockfile_mode=update --@rules_rust//rust/toolchain/channel=nightly \
      //:program 2>&1 | tee "$TMPDIR/downstream.log"
    bazel --output_user_root="$TMPDIR/bazel-downstream" info output_base > "$TMPDIR/downstream.base"
    bazel --output_user_root="$TMPDIR/bazel-downstream" shutdown
  )
  grep -q 'INFO: Analyzed target //:program' "$TMPDIR/downstream.log"
  selected_nix_toolchain "$TMPDIR/downstream.log" "$(cat "$TMPDIR/downstream.base")"

  mkdir -p "$out"
  cp "$TMPDIR"/upstream.log* "$TMPDIR"/downstream.log* downstream/MODULE.bazel "$out/"
''
