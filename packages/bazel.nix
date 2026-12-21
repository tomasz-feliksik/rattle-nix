# Bazel for Rattle. Upstream pins 9.3.1 (rattle/.bazelversion); the pinned
# nixpkgs ships 9.3.3, and module resolution of upstream's 9.3.1-written
# lockfile works under it (docs/bazel-offline-deps.md § 1). nixpkgs' launcher
# refuses a tree whose .bazelversion names another version unless
# USE_BAZEL_VERSION says which one to run.
{
  writeShellApplication,
  bazel_9,
}:
writeShellApplication {
  name = "bazel";
  text = ''
    export USE_BAZEL_VERSION=${bazel_9.version}
    exec ${bazel_9}/bin/bazel "$@"
  '';
  passthru.unwrapped = bazel_9;
}
