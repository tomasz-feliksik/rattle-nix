# Milestone D: upstream's two smoke tests, run by Bazel offline in the Nix
# sandbox with the bootstrapped compiler at build/rattle (README.md § Testing,
# brief § Proof checks):
#
# - //tests/programs/cat, built with its proofs checked, then run with
#   "hello\n" on stdin; stdout must be exactly that, newline included;
# - //tests/runner/stack:stack_test must pass, and its log must list the same
#   results as upstream's report.txt beside it.
#
# Building cat checks the proofs of the library it uses, so this needs the
# compiler: it is not one of CI's cheap checks.
{
  runCommandCC,
  bazel,
  bazelTools,
  bazelWorkspace,
  rattle,
  rattle-src,
}:
runCommandCC "rattle-smoke" {
  nativeBuildInputs = [bazel];
} ''
  ${bazelWorkspace {inherit rattle;}}
  cd tree/rattle
  bazel_flags+=(--lockfile_mode=error)
  b() { bazel --output_user_root="$TMPDIR/bazel" "$@"; }

  b build "''${bazel_flags[@]}" //tests/programs/cat
  printf 'hello\n' | b run "''${bazel_flags[@]}" //tests/programs/cat > "$TMPDIR/cat.out"
  printf 'hello\n' | cmp - "$TMPDIR/cat.out"

  # Bazel starts its test wrapper by `#!/usr/bin/env bash`, which the sandbox
  # lacks; packages/bazel-tools.nix is the same @bazel_tools, patched.
  b test "''${bazel_flags[@]}" --override_repository=bazel_tools=${bazelTools} \
    //tests/runner/stack:stack_test
  grep -E '^(ok|FAILED|ignored) |passed, ' bazel-testlogs/tests/runner/stack/stack_test/test.log \
    | diff ${rattle-src}/rattle/tests/runner/stack/report.txt -
  b shutdown

  mkdir -p "$out"
  cp "$TMPDIR/cat.out" "$out/"
  cp bazel-testlogs/tests/runner/stack/stack_test/test.log "$out/stack_test.log"
''
