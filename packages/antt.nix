# Standalone AnTT: the `antt` checker and the `antt-core` slow-kernel rechecker,
# with the standard library (`std`) a project mounts.
#
# Built from antt/'s own workspace root on purpose: Cargo reads profiles only
# there, and its [profile.release] sets `overflow-checks = true`, without which
# wrapping arithmetic could yield proofs of ⊥ (antt/README.md, "Embedding").
# crates/antt/build.rs refuses a release build that lacks that Cargo.toml.
# mimalloc compiles C, which stdenv's compiler provides.
#
# This is the glibc build a user runs. The bootstrap's stage 0 builds its own
# musl AnTT with an allocator override (rattle/bootstrap/steps.sh); that stays
# inside the bootstrap until the two are shown equivalent.
{
  lib,
  makeRustPlatform,
  toolchain,
  rattle-notices,
  rattle-src,
  version,
}: let
  rustPlatform = makeRustPlatform {
    cargo = toolchain;
    rustc = toolchain;
  };
  anttCrates = rustPlatform.importCargoLock {lockFile = "${rattle-src}/antt/Cargo.lock";};
in
  rustPlatform.buildRustPackage {
    pname = "antt";
    inherit version;

    src = "${rattle-src}/antt";
    cargoLock.lockFile = "${rattle-src}/antt/Cargo.lock";

    cargoBuildFlags = [
      "-p"
      "antt"
      "-p"
      "antt-core"
    ];

    # Upstream's own suite (./devloop.sh) needs ~25 GB of disk for the test
    # programs and is not what a package proves; checks.antt exercises the
    # installed result instead.
    doCheck = false;

    postInstall = ''
      # std's files are symlinks into third_party/; dereference them, as
      # antt/README.md asks ("copy folders such as lib/ with cp -rL").
      mkdir -p "$out/share/antt"
      cp -rL lib "$out/share/antt/lib"
      # NOTICE.md names its texts as third_party/…, beside itself.
      doc="$out/share/doc/antt"
      install -Dm644 -t "$doc" LICENSE NOTICE.md
      cp -r ${rattle-notices}/notices/antt/third_party ${rattle-notices}/notices/toolchain "$doc/"

      # The crates: Rust's standard library's, then every one in Cargo.lock,
      # more than the binaries link. The compiler's set lacks some (mimalloc).
      cp -r --no-preserve=mode ${rattle-notices}/notices/crates "$doc/crates"
      for crate in ${anttCrates}/*/; do
        name=$(basename "$crate")
        found=$(cd -L "$crate" && find -L . -type f -regextype posix-extended \
          -regex '.*/((UN)?LICEN[CS]E|NOTICE|COPY|AUTHORS)[^/]*')
        [ -n "$found" ] || { echo "antt: $name has no licence file" >&2; exit 1; }
        mkdir -p "$doc/crates/$name"
        (cd -L "$crate" && xargs cp -L --no-preserve=mode --parents -t "$doc/crates/$name") <<< "$found"
      done
    '';

    meta = {
      description = "AnTT, the cubical-type-theory proof assistant behind Rattle's contracts";
      homepage = "https://github.com/anthropics/rattle/tree/main/antt";
      license = lib.licenses.asl20;
      mainProgram = "antt";
      platforms = ["x86_64-linux"];
    };
  }
