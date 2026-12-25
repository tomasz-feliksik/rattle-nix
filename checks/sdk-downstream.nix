# Milestone D: a project of the SDK's user, built offline in the Nix sandbox
# through the SDK's own commands (brief § Proof checks, items 2 and 3).
#
# 1. `rattle-sdk-init` makes a project with no parent checkout, `bazel run
#    //:program` builds it with its proof of `max` checked, and the program
#    exits 0.
# 1. `//...` names the project's own targets only, though direnv and `nix build`
#    link Rattle's source tree into the project.
# 1. `bazel run //:program.dev`, the script that rechecks a crate as it is
#    edited, starts and passes. Bazel generates it with a shebang of its own.
# 1. A copy with a false but well-typed postcondition (`result ≡ x`, which
#    fails when x < y) must fail its proof, and on that obligation: the build
#    fails, and the log names `max`'s goal and the tactic's verdict. A missing
#    dependency, a syntax error or a network failure fails without those lines,
#    and so fails this check. It uses its own output root, so no proof result
#    of the first build can be reused.
{
  runCommandCC,
  util-linux,
  rattle-sdk,
  bazelRustToolchain,
}:
runCommandCC "rattle-sdk-downstream" {
  # The .dev script takes a lock with flock.
  nativeBuildInputs = [rattle-sdk util-linux];
} ''
  # A home with a space in it, and an rc file left by an SDK whose toolchain is
  # gone: the wrapper must quote the one and replace the other.
  export HOME="$TMPDIR/home dir"
  sdkState="$HOME/.cache/rattle-sdk/${baseNameOf rattle-sdk.tree}"
  mkdir -p "$sdkState"
  echo "common --override_repository=${bazelRustToolchain.repoName}=/nix/store/gone" > "$sdkState/sdk.bazelrc"
  # linux-sandbox cannot mount /sys inside the Nix sandbox
  # (packages/bazel-workspace.nix); users' builds keep Bazel's default.
  flags=(--spawn_strategy=processwrapper-sandbox)

  rattle-sdk-init project
  mkdir -p project/.direnv/flake-inputs
  ln -s ${rattle-sdk.tree}/share/rattle-sdk project/.direnv/flake-inputs/source
  ln -s ${rattle-sdk.tree}/share/rattle-sdk project/result
  queryStatus=0
  (
    cd project
    bazel --output_user_root="$TMPDIR/bazel" query //... > "$TMPDIR/targets" 2> "$TMPDIR/query.log"
  ) || queryStatus=$?
  if [ "$queryStatus" -ne 0 ] || ! grep -qx '//:program' "$TMPDIR/targets" || grep -v '^//:' "$TMPDIR/targets"; then
    tail -n 20 "$TMPDIR/query.log"
    echo "//... does not name exactly the project's own targets" >&2
    exit 1
  fi

  status=0
  (
    cd project
    # `bazel run` exits with the program's status.
    bazel --output_user_root="$TMPDIR/bazel" run "''${flags[@]}" //:program > "$TMPDIR/good.log" 2>&1
  ) || status=$?
  devStatus=0
  (
    cd project
    bazel --output_user_root="$TMPDIR/bazel" run "''${flags[@]}" //:program.dev > "$TMPDIR/dev.log" 2>&1
  ) || devStatus=$?
  (cd project && bazel --output_user_root="$TMPDIR/bazel" shutdown)
  cat "$TMPDIR/good.log" "$TMPDIR/dev.log"
  test "$status" -eq 0
  grep -q 'INFO: Build completed successfully' "$TMPDIR/good.log"
  test "$devStatus" -eq 0
  grep -q 'program passes its trial' "$TMPDIR/dev.log"

  rattle-sdk-init false-contract
  sed -i 's/ensures { result ≡ specs.larger x y }/ensures { result ≡ x }/' false-contract/src/main.rt
  grep -q 'ensures { result ≡ x }' false-contract/src/main.rt
  status=0
  (
    cd false-contract
    bazel --output_user_root="$TMPDIR/bazel-false" build "''${flags[@]}" //:program > "$TMPDIR/false.log" 2>&1
  ) || status=$?
  (cd false-contract && bazel --output_user_root="$TMPDIR/bazel-false" shutdown)
  cat "$TMPDIR/false.log"
  test "$status" -ne 0
  grep -q 'Checking the theorem of //:program failed' "$TMPDIR/false.log"
  grep -q '`grind_qf`: the goal does not follow' "$TMPDIR/false.log"
  grep -q 'the goal fails, where it asks for `max-ensures-as-written' "$TMPDIR/false.log"

  mkdir -p "$out"
  cp "$TMPDIR/good.log" "$TMPDIR/dev.log" "$TMPDIR/false.log" "$out/"
''
