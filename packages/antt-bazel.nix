# AnTT as upstream's Bazel build makes it (@antt_src//:antt, the binary the
# SDK's proof rules run), compiled offline in the Nix sandbox with the Nix
# nightly. Upstream's crate flags apply (-Copt-level=3, no LTO), so it is not
# bit-identical to packages.antt, which Cargo builds with fat LTO.
{
  runCommandCC,
  bazel,
  bazelWorkspace,
  version,
}:
runCommandCC "antt-bazel-${version}" {
  nativeBuildInputs = [bazel];
  meta.mainProgram = "antt";
} ''
  ${bazelWorkspace {}}
  cd tree/rattle
  # The build is bound by its critical path (281 of 283 s measured with 6
  # jobs), so a few jobs suffice and leave memory to concurrent builds.
  bazel --output_user_root="$TMPDIR/bazel" build "''${bazel_flags[@]}" \
    --lockfile_mode=error --jobs=6 @antt_src//:antt
  install -Dm755 "$(bazel --output_user_root="$TMPDIR/bazel" cquery "''${bazel_flags[@]}" \
    --output=files @antt_src//:antt 2>/dev/null)" "$out/bin/antt"
  bazel --output_user_root="$TMPDIR/bazel" shutdown
''
