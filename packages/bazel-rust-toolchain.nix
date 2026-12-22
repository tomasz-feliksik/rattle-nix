# The Rust toolchain repository rules_rust generates for upstream Rattle,
# made runnable on NixOS, for --override_repository=${repoName}=<this>.
#
# Nothing in it is written here. The archives are the ones upstream's
# rattle/MODULE.bazel names, checked against the hashes it records
# (packages/upstream-rust-toolchain.nix); rules_rust itself unpacks them and
# writes the BUILD file, with upstream's version, edition and rustc flags, in
# an offline `bazel fetch`. The only change is the one NixOS needs: the
# official binaries expect /lib64/ld-linux-x86-64.so.2, absent in the Nix
# sandbox, so autoPatchelf points them at Nix's glibc. Measured:
# docs/build-log.md, "the Rust toolchain, generated".
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  zlib,
  bazel,
  bazelRepositoryCache,
  rattle-src,
  upstreamRustToolchain,
}: let
  inherit (upstreamRustToolchain) date archives;
  # The canonical name rules_rust 0.74.0 gives the x86-64 Linux nightly
  # toolchain; Bazel 9 accepts it, without @@, for --override_repository.
  repoName = "rules_rust++rust+rust_linux_x86_64__x86_64-unknown-linux-gnu__nightly_tools";

  cacheEntry = archive: let
    file = fetchurl {
      inherit (archive) url sha256;
      name = "rust-${archive.name}-nightly-${date}-x86_64-unknown-linux-gnu.tar.gz";
    };
  in ''
    mkdir -p "rc/content_addressable/sha256/${archive.sha256}"
    cp ${file} "rc/content_addressable/sha256/${archive.sha256}/file"
  '';
in
  stdenv.mkDerivation {
    pname = "rattle-bazel-rust-toolchain";
    version = "nightly-${date}";

    dontUnpack = true;
    nativeBuildInputs = [bazel autoPatchelfHook];
    buildInputs = [zlib stdenv.cc.cc.lib];
    # The released binaries, as rules_rust would run them; only patched.
    dontStrip = true;

    buildPhase = ''
      runHook preBuild
      export HOME="$TMPDIR/home"
      mkdir -p "$HOME" tree
      cp -r ${rattle-src}/rattle ${rattle-src}/antt ${rattle-src}/x86-model tree/
      chmod -R u+w tree
      cp -rL ${bazelRepositoryCache} rc
      chmod -R u+w rc
      ${lib.concatMapStrings cacheEntry archives}

      cd tree/rattle
      b() { bazel --output_user_root="$TMPDIR/bazel" "$@"; }
      b fetch --repository_cache="$TMPDIR/rc" --lockfile_mode=error --repo=@@${repoName}
      cp -rL "$(b info output_base)/external/${repoName}" "$TMPDIR/repo"
      b shutdown
      cd "$TMPDIR"
      grep -q 'iso_date = "${date}"' repo/BUILD.bazel
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall
      cp -r repo "$out"
      chmod -R u+w "$out"
      runHook postInstall
    '';

    passthru = {inherit repoName date;};
  }
