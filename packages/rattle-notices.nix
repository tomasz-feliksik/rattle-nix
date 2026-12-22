# The licences and notices of everything linked into the compiler, which
# upstream says have "to go wherever" the binary goes (rattle/bootstrap/
# notices.sh). musl, LLVM's unwinder, Rust's std and the crates carry terms
# that ask for their text with every copy; LICENSE and NOTICE alone only point
# at them.
#
# Upstream's script runs unchanged, so its own refusals hold: a crate whose
# licence nobody has read, or that has no licence file, fails this build. It
# expects a network only to fetch crates; here cargo resolves them from
# vendored directories, as in packages/rattle-bootstrap.nix.
#
# packages/rattle.nix and packages/antt.nix install the result, so the texts
# travel with every copy; the release carries the archive.
{
  runCommand,
  rustPlatform,
  gnutar,
  gzip,
  stdenv,
  toolchain,
  antt,
  rattle-src,
  version,
}: let
  extraCrates = rustPlatform.importCargoLock {lockFile = ./rattle-notices/Cargo.lock;};
in
  runCommand "rattle-notices-${version}" {
    nativeBuildInputs = [toolchain stdenv.cc gnutar gzip];
    allowedReferences = [];
  } ''
    export HOME="$TMPDIR/home" CARGO_HOME="$TMPDIR/cargo"
    mkdir -p "$HOME" "$CARGO_HOME" crates
    for crate in ${antt.cargoDeps}/*/ ${extraCrates}/*/; do
      cp -rL --no-preserve=mode "$crate" crates/
    done
    cat > "$CARGO_HOME/config.toml" <<EOF
    [source.crates-io]
    replace-with = "vendored-sources"

    [source.vendored-sources]
    directory = "$PWD/crates"

    [net]
    offline = true
    EOF

    # The script copies the toolchain's licence folder out of its sysroot; in
    # the store that is read-only directories of symlinks, which cp cannot
    # fill. So `rustc --print sysroot` names a view with real, writable files.
    mkdir -p sysroot/share/doc bin
    ln -s ${toolchain}/lib sysroot/lib
    cp -rL --no-preserve=mode ${toolchain}/share/doc/rust sysroot/share/doc/rust
    cat > bin/rustc <<EOF
    #!${stdenv.shell}
    if [ "\$*" = "--print sysroot" ]; then echo "$PWD/sysroot"; else exec ${toolchain}/bin/rustc "\$@"; fi
    EOF
    chmod +x bin/rustc
    export PATH="$PWD/bin:$PATH"

    cp -r --no-preserve=mode ${rattle-src} source
    bash source/rattle/bootstrap/notices.sh

    mkdir -p "$out"
    cp -r source/rattle/build/notices "$out/notices"
    # One file for a release, with nothing in it that varies between builds.
    tar --sort=name --owner=0 --group=0 --numeric-owner --mode=u=rwX,go=rX --mtime=@1 \
      -C source/rattle/build -c notices | gzip -9n > "$out/notices.tar.gz"
  ''
