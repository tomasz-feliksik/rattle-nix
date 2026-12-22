# The Rattle compiler, built by upstream's full bootstrap (rattle/bootstrap.sh):
# stage 0 is a musl AnTT built by Cargo, stage 1 a minimal compiler AnTT builds
# from the reference implementation and a proved backend, stages 2–5 the
# compiler building itself; stages 4 and 5 must be byte-identical.
#
# Upstream estimates 4–6 h on 12 cores and 32 GiB RAM. The derivation runs the
# script unchanged; Nix's part is only what the sandbox lacks:
#
# 1. Interpreters. Scripts that run each other (RUSTC_WRAPPER=for-musl.sh,
#    hash_sources.sh, stage0.sh, …) start with #!/bin/bash. patchShebangs
#    rewrites those headers only; the source hashes the bootstrap computes
#    cover *.rt and *.antt files, not scripts (steps.sh hash_compiler,
#    hash_logic).
# 1. Crates. Cargo resolves from the crates AnTT's package already vendored
#    from antt/Cargo.lock, offline, through $CARGO_HOME/config.toml — the one
#    Cargo setting build_image's `env -i` passes on. Upstream's own lock edits
#    (the mimalloc patch, the copied image lock) and require_same_crates stay.
# 1. A writable HOME and a C-locale build tree; the source is the whole
#    checkout, because the compiler expects sibling antt/ and x86-model/.
{
  lib,
  stdenv,
  bash,
  coreutils,
  diffutils,
  findutils,
  gawk,
  gnugrep,
  gnused,
  toolchain,
  antt,
  rattle-src,
  version,
}:
stdenv.mkDerivation {
  pname = "rattle-bootstrap";
  inherit version;

  src = rattle-src;

  strictDeps = true;
  nativeBuildInputs = [
    toolchain
    bash
    coreutils
    diffutils
    findutils
    gawk
    gnugrep
    gnused
  ];

  # Hours of work that schedule their own parallelism (steps.sh sizes stage 1
  # by MemAvailable at 4.3 GB per job, and by nproc). nproc honours
  # OMP_NUM_THREADS, so `--cores` caps it below; JOBS would override the
  # memory limit as well.
  requiredSystemFeatures = ["big-parallel"];

  postPatch = ''
    patchShebangs --build rattle
  '';

  configurePhase = ''
    runHook preConfigure
    export HOME="$TMPDIR/home" CARGO_HOME="$TMPDIR/cargo"
    mkdir -p "$HOME" "$CARGO_HOME"
    cat > "$CARGO_HOME/config.toml" <<EOF_CARGO
    [source.crates-io]
    replace-with = "vendored-sources"

    [source.vendored-sources]
    directory = "${antt.cargoDeps}"

    [net]
    offline = true
    EOF_CARGO
    runHook postConfigure
  '';

  buildPhase = ''
    runHook preBuild
    export OMP_NUM_THREADS="$NIX_BUILD_CORES"
    bash rattle/bootstrap.sh
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 rattle/build/rattle "$out/bin/rattle"
    install -Dm644 -t "$out/share/doc/rattle" LICENSE NOTICE
    runHook postInstall
  '';

  # The installed compiler must be the bootstrap's bytes: no stripping, no
  # interpreter or RPATH rewriting, and a check that fixup kept them.
  dontStrip = true;
  dontPatchELF = true;
  postFixup = ''
    cmp rattle/build/rattle "$out/bin/rattle"
  '';

  meta = {
    description = "Rattle, a verified Rust-like systems language (full bootstrap from AnTT)";
    homepage = "https://github.com/anthropics/rattle";
    license = lib.licenses.asl20;
    mainProgram = "rattle";
    platforms = ["x86_64-linux"];
  };
}
