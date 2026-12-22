# Milestone B gate: the packaged AnTT checks a real upstream example — the
# `Bag` higher inductive type from antt/README.md — in a fresh project that
# mounts only the packaged std, and refuses the same file with a false
# postcondition for the intended reason.
#
# 1. Accepted: verdict `accepted`, `trust.clean` (no axiom, nothing taken on
#    trust from a cache — the cache directory is new).
# 1. Rechecked: `antt-core`, the slow kernel, re-admits `bag.total` from the
#    terms the check wrote (antt/README.md "Trusted base").
# 1. Rejected: `total : … ≡ 25` exits 1 with verdict `rejected:user`, and the
#    only failing declaration is `total`, by `TypeMismatch` — so a missing
#    import, a parse error or a broken mount cannot pass for a refuted proof.
#
# `antt` provides bin/antt; `anttCore` provides bin/antt-core and std. Passing
# a different build as `antt` has the packaged slow kernel re-admit what that
# build wrote.
{
  runCommand,
  jq,
  antt,
  anttCore ? antt,
  name ? "antt-bag-check",
}:
runCommand name {
  nativeBuildInputs = [jq];
} ''
  export HOME="$TMPDIR"

  # project DIR: a library `bag` with the example, mounting the packaged std.
  project() {
    mkdir -p "$1/src"
    install -m 644 ${./antt-bag/src/Lib.antt} "$1/src/Lib.antt"
    printf '{"name": "bag", "mounts": {"std": "%s"}}\n' "${anttCore}/share/antt/lib" > "$1/antt-project.json"
  }

  project good
  ANTT_CACHE_DIR="$TMPDIR/cache-good" ${antt}/bin/antt report good > good.json
  jq -e '.verdict == "accepted" and .trust.clean' good.json > /dev/null \
    || { echo "expected an accepted, clean verdict:" >&2; jq '{verdict, trust}' good.json >&2; exit 1; }

  ${anttCore}/bin/antt-core --show bag.total "$TMPDIR/cache-good" > recheck.txt
  tail -n 2 recheck.txt
  grep -q 'axioms: none' recheck.txt
  test "$(tail -n 1 recheck.txt)" = passed

  project bad
  sed -i 's/≡ 24$/≡ 25/' bad/src/Lib.antt
  grep -q '≡ 25$' bad/src/Lib.antt
  rc=0
  ANTT_CACHE_DIR="$TMPDIR/cache-bad" ${antt}/bin/antt report bad > bad.json || rc=$?
  test "$rc" = 1 || { echo "expected exit status 1 for the false postcondition, got $rc" >&2; exit 1; }
  jq -e '.verdict == "rejected:user"' bad.json > /dev/null
  failing=$(jq -c '[.modules[] | select(.library == "bag") | .declaration_reports[]
                    | select((.errors | length) > 0) | {name, kinds: [.errors[].kind]}]' bad.json)
  test "$failing" = '[{"name":"total","kinds":["TypeMismatch"]}]' \
    || { echo "expected only total to fail, by TypeMismatch; got $failing" >&2; exit 1; }

  mkdir -p "$out"
  cp good.json bad.json recheck.txt "$out/"
''
