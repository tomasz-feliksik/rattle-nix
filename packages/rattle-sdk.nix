# The Rattle SDK: the bootstrapped compiler with the source tree it was built
# from, a Bazel that knows where both are, and a project template.
#
#   bin/rattle                        the compiler
#   bin/bazel                         Bazel 9 with the SDK's settings (below)
#   bin/rattle-sdk-init DIR           a new project from the template
#   share/rattle-sdk/{rattle,antt,x86-model}
#                                     the locked source, read-only; the model
#                                     loader resolves x86-model beside rattle/
#   share/rattle-sdk/rattle/build/rattle   the compiler again, where
#                                     //:bootstrapped and the rules look for it
#   share/rattle-sdk/repository-cache every module, crate and archive the build
#                                     fetches (packages/bazel-deps.json)
#   share/rattle-sdk/template/        packages/rattle-sdk/template
#
# A project names `rattle` with a bare bazel_dep and holds no store path: the
# wrapper supplies --override_module, so an SDK update needs no project edit.
# Bazel 9 locks its repository cache, so the wrapper copies the read-only one
# once per SDK tree into $XDG_CACHE_HOME/rattle-sdk/ and writes the rc file that
# names store paths on every run, so an update never leaves an old one behind; output roots, lockfile writes
# and convenience links stay in the user's directories, never the store.
{
  lib,
  runCommand,
  writeShellApplication,
  coreutils,
  bash,
  bazel,
  rattle,
  rattle-src,
  bazelRepositoryCache,
  bazelRustToolchain,
  upstreamRustToolchain,
}: let
  tree = runCommand "rattle-sdk-tree-${rattle.version}" {nativeBuildInputs = [bash];} ''
    sdk="$out/share/rattle-sdk"
    mkdir -p "$sdk"
    cp -r ${rattle-src}/rattle ${rattle-src}/antt ${rattle-src}/x86-model "$sdk/"
    chmod -R u+w "$sdk"
    # Bazel actions run rattle/bazel/*.sh directly; NixOS has no /bin/bash.
    patchShebangs "$sdk/rattle"
    # NAME.dev's script is text inside a rule, which patchShebangs does not see.
    substituteInPlace "$sdk/rattle/bazel/dev.bzl" \
      --replace-fail '"""#!/bin/bash' '"""#!${lib.getExe bash}'
    mkdir -p "$sdk/rattle/build"
    ln -s ${lib.getExe rattle} "$sdk/rattle/build/rattle"
    ln -s ${bazelRepositoryCache} "$sdk/repository-cache"
    cp -r ${./rattle-sdk/template} "$sdk/template"
    chmod -R u+w "$sdk/template"
    # Upstream's lockfile, so the first build resolves the module graph
    # offline: without one Bazel downloads every module's metadata.json, which
    # changes with each release and cannot be pinned (docs/bazel-offline-deps.md).
    install -m 644 ${rattle-src}/rattle/MODULE.bazel.lock "$sdk/template/MODULE.bazel.lock"
    # rules_rust reads toolchain settings only from the root module, so the
    # project carries upstream's rust.toolchain call verbatim and names the
    # same nightly, edition and rustc flags as Rattle with any Bazel. With the
    # wrapper it is not load-bearing: rules_rust's default nightly has the same
    # date-free repository name, which the override replaces (measured,
    # docs/build-log.md).
    cat ${builtins.toFile "rust-toolchain.bazel" upstreamRustToolchain.block} >> "$sdk/template/MODULE.bazel"
  '';

  sdk = "${tree}/share/rattle-sdk";

  bazelWrapper = writeShellApplication {
    name = "bazel";
    runtimeInputs = [coreutils];
    text = ''
      # Bazel accepts --version only as its first argument, before any rc file.
      if [ "''${1:-}" = --version ]; then exec ${lib.getExe bazel} "$@"; fi
      state="''${XDG_CACHE_HOME:-$HOME/.cache}/rattle-sdk/${baseNameOf tree}"
      mkdir -p "$state"
      # Two runs may race; each writes privately and renames into place.
      scratch=$(mktemp -d "$state/.new.XXXXXX")
      if [ ! -e "$state/repository-cache" ]; then
        cp -rL --no-preserve=mode ${sdk}/repository-cache "$scratch/repository-cache"
        mv -T "$scratch/repository-cache" "$state/repository-cache" 2>/dev/null || true
      fi
      cat > "$scratch/sdk.bazelrc" <<EOF
      common --override_module=rattle=${sdk}/rattle
      common --override_repository=${bazelRustToolchain.repoName}=${bazelRustToolchain}
      common "--repository_cache=$state/repository-cache"
      build --@rules_rust//rust/toolchain/channel=nightly
      EOF
      mv "$scratch/sdk.bazelrc" "$state/sdk.bazelrc"
      rm -rf "$scratch"
      # --bazelrc replaces the home rc file, so it is passed on explicitly.
      rc=(--bazelrc="$state/sdk.bazelrc")
      if [ -f "$HOME/.bazelrc" ]; then rc+=(--bazelrc="$HOME/.bazelrc"); fi
      exec ${lib.getExe bazel} "''${rc[@]}" "$@"
    '';
  };

  init = writeShellApplication {
    name = "rattle-sdk-init";
    runtimeInputs = [coreutils];
    text = ''
      if [ $# -ne 1 ]; then
        echo "usage: rattle-sdk-init DIR  (DIR must not exist yet)" >&2
        exit 2
      fi
      if [ -e "$1" ]; then
        echo "rattle-sdk-init: $1 already exists" >&2
        exit 1
      fi
      cp -r ${sdk}/template "$1"
      chmod -R u+w "$1"
      echo "Created $1. Build and run it with: cd $1 && bazel run //:program"
    '';
  };
in
  runCommand "rattle-sdk-${rattle.version}" {
    passthru = {inherit tree;};
    meta = {
      description = "Rattle compiler, matching source tree, Bazel rules and offline dependencies";
      mainProgram = "bazel";
      platforms = ["x86_64-linux"];
    };
  } ''
    mkdir -p "$out/bin" "$out/share"
    ln -s ${sdk} "$out/share/rattle-sdk"
    ln -s ${lib.getExe rattle} "$out/bin/rattle"
    ln -s ${lib.getExe bazelWrapper} "$out/bin/bazel"
    ln -s ${lib.getExe init} "$out/bin/rattle-sdk-init"
  ''
