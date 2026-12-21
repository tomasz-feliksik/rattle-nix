# Shell that materialises a writable Bazel workspace for upstream Rattle in the
# current directory, for builds that run with no network (the Nix sandbox):
#
#   tree/{rattle,antt,x86-model}  the locked source; Bazel writes into
#                                 rattle/ and the model loader resolves the
#                                 siblings beside it, so all three are copied
#   rc/                           a writable copy of the repository cache
#   $bazel_flags (bash array)     the flags every offline invocation needs
#
# `rattle` is the compiler for build/rattle, which //:bootstrapped needs to
# exist even for analysis; null puts a placeholder there that fails if run.
{
  lib,
  bash,
  bazelRepositoryCache,
  bazelRustToolchain,
  rattle-src,
}: {
  rattle ? null,
}: ''
  export HOME="$TMPDIR/home"
  mkdir -p "$HOME" tree
  cp -r ${rattle-src}/rattle ${rattle-src}/antt ${rattle-src}/x86-model tree/
  chmod -R u+w tree
  # Bazel runs rattle/bazel/*.sh directly; their #!/bin/bash does not exist here.
  patchShebangs --build tree/rattle
  mkdir -p tree/rattle/build
  ${
    if rattle == null
    then ''
      printf '#!${bash}/bin/bash\necho "placeholder: no compiler in this workspace" >&2\nexit 1\n' > tree/rattle/build/rattle
      chmod +x tree/rattle/build/rattle
    ''
    else ''
      install -m 755 ${lib.getExe rattle} tree/rattle/build/rattle
    ''
  }
  cp -rL ${bazelRepositoryCache} rc
  chmod -R u+w rc

  # linux-sandbox, Bazel's default action sandbox, cannot mount /sys inside the
  # Nix sandbox. processwrapper-sandbox needs no namespaces and still gives each
  # action a tree of only its declared inputs; the Nix sandbox does the rest.
  bazel_flags=(
    --repository_cache="$PWD/rc"
    --override_repository=${bazelRustToolchain.repoName}=${bazelRustToolchain}
    --spawn_strategy=processwrapper-sandbox
  )
''
