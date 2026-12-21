# Milestone A gate: the pinned toolchain is the nightly upstream names, and it
# links a static musl executable the way bootstrap/for-musl.sh does
# (--target x86_64-unknown-linux-musl, -Clinker=rust-lld) — checked before
# anyone spends hours on the bootstrap.
{
  lib,
  runCommand,
  file,
  toolchain,
  rattle-src,
}: let
  spec = (builtins.fromTOML (builtins.readFile "${rattle-src}/antt/rust-toolchain.toml")).toolchain;
  date = lib.removePrefix "nightly-" spec.channel;
in
  runCommand "rattle-toolchain-musl-smoke" {
    nativeBuildInputs = [toolchain file];
  } ''
    rustc -Vv | tee rustc-version
    grep -q '^commit-date: ' rustc-version
    # A nightly's commit date is the day before its channel date.
    expected=$(date -u -d '${date} -1 day' +%F)
    grep -qx "commit-date: $expected" rustc-version \
      || { echo "expected rustc commit-date $expected for nightly-${date}" >&2; exit 1; }

    sysroot=$(rustc --print sysroot)
    test -d "$sysroot/lib/rustlib/x86_64-unknown-linux-musl/lib" \
      || { echo "musl standard library missing from $sysroot" >&2; exit 1; }

    cat > hello.rs <<'RS'
    fn main() { println!("hello from musl"); }
    RS
    rustc --edition 2021 -O --target x86_64-unknown-linux-musl -Clinker=rust-lld hello.rs -o hello
    file hello | tee file-info
    grep -Eq 'static(-pie)? linked|statically linked' file-info
    test "$(./hello)" = "hello from musl"

    mkdir -p $out
    cp rustc-version file-info $out/
  ''
