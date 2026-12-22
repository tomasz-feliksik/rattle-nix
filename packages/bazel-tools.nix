# @bazel_tools as Bazel 9 embeds it, with its scripts' shebangs patched, for
# `bazel test` inside the Nix sandbox: Bazel runs tools/test/test-setup.sh and
# generate-xml.sh by their `#!/usr/bin/env bash`, and the sandbox has no
# /usr/bin/env (NixOS hosts do, so users need none of this). Passed as
# --override_repository=bazel_tools=…; measured 2026-12-21 in
# docs/build-log.md, milestone D part 2.
{
  runCommand,
  bash,
  bazel,
}:
runCommand "bazel-tools-${bazel.unwrapped.version}" {nativeBuildInputs = [bash bazel];} ''
  export HOME="$TMPDIR/home"
  mkdir -p "$HOME" empty
  # The first command extracts the install base, embedded_tools included.
  (cd empty && bazel --output_user_root="$TMPDIR/bazel" version > /dev/null)
  (cd empty && bazel --output_user_root="$TMPDIR/bazel" shutdown)
  tools=("$TMPDIR"/bazel/install/*/embedded_tools)
  test -d "''${tools[0]}/tools/test"
  cp -r "''${tools[0]}" "$out"
  chmod -R u+w "$out"
  patchShebangs "$out/tools/test"
  ! grep -rl '^#!/usr/bin/env' "$out/tools/test"
''
