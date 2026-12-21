# Milestone D, first gate: with network access blocked (the Nix sandbox) and
# only declared inputs, Bazel 9.3.3 resolves the module graph from the
# repository cache, fetches antt's crates and tinyjson from it, configures the
# C toolchain from stdenv and the Rust toolchain from the Nix nightly, and
# analyses targets from two roots:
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
  rattle-src,
}:
runCommandCC "rattle-bazel-offline-analysis" {
  nativeBuildInputs = [bazel];
} ''
  ${bazelWorkspace {}}
  tree="$PWD/tree/rattle"
  bazel_flags+=(--nobuild --toolchain_resolution_debug=rust:toolchain_type)

  # analyse LOG: the analysis succeeded, and the only Rust toolchain selected is
  # the overriding Nix one. Without the override the hub points at rules_rust's
  # downloaded `…__nightly_tools` (upstream root) or `…__stable_tools`
  # (downstream root) instead.
  selected_nix_toolchain() {
    grep -q 'INFO: Analyzed' "$1"
    grep -oE 'Selected @@[^ ]+ to run on' "$1" | sort -u | tee "$1.selected"
    test -s "$1.selected"
    ! grep -v '^Selected @@rules_rust++rust+rust_toolchains//:rust_toolchain to run on$' "$1.selected"
  }

  (
    cd "$tree"
    bazel --output_user_root="$TMPDIR/bazel" build "''${bazel_flags[@]}" --lockfile_mode=error \
      //tests/programs/cat //tests/runner/stack:stack_test 2>&1 | tee "$TMPDIR/upstream.log"
    bazel --output_user_root="$TMPDIR/bazel" shutdown
  )
  grep -q 'INFO: Analyzed 2 targets' "$TMPDIR/upstream.log"
  selected_nix_toolchain "$TMPDIR/upstream.log"

  # The downstream root. Three adaptations, each measured necessary:
  # - local_path_override's relative "../.." becomes the workspace's path;
  # - rules_rust's toolchain settings in rattle/MODULE.bazel apply only where
  #   Rattle is the root, so a downstream root otherwise gets rules_rust's
  #   default *stable* Rust; it must name the hub to override it, and select
  #   the nightly channel as upstream's .bazelrc does;
  # - with no lockfile Bazel downloads every module's metadata.json, which
  #   changes with each release and cannot be pinned; upstream's lockfile
  #   seeds it (--lockfile_mode=update then rewrites it offline).
  cp -r ${rattle-src}/rattle/tests/outside downstream
  chmod -R u+w downstream
  sed -i "s|path = \"\.\./\.\.\",.*|path = \"$tree\",|" downstream/MODULE.bazel
  grep -q "path = \"$tree\"," downstream/MODULE.bazel
  cat >> downstream/MODULE.bazel <<'MODULE'

  bazel_dep(name = "rules_rust", version = "0.74.0")
  rust = use_extension("@rules_rust//rust:extensions.bzl", "rust")
  use_repo(rust, "rust_toolchains")
  MODULE
  install -m 644 ${rattle-src}/rattle/MODULE.bazel.lock downstream/MODULE.bazel.lock
  (
    cd downstream
    bazel --output_user_root="$TMPDIR/bazel-downstream" build "''${bazel_flags[@]}" \
      --lockfile_mode=update --@rules_rust//rust/toolchain/channel=nightly \
      //:program 2>&1 | tee "$TMPDIR/downstream.log"
    bazel --output_user_root="$TMPDIR/bazel-downstream" shutdown
  )
  grep -q 'INFO: Analyzed target //:program' "$TMPDIR/downstream.log"
  selected_nix_toolchain "$TMPDIR/downstream.log"

  mkdir -p "$out"
  cp "$TMPDIR"/upstream.log* "$TMPDIR"/downstream.log* downstream/MODULE.bazel "$out/"
''
