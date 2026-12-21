# The generated Bazel Rust toolchain runs in the Nix sandbox, which has no
# /lib64/ld-linux-x86-64.so.2: its rustc reports upstream's nightly and
# compiles, links and runs a program against its own standard library. Only
# autoPatchelf makes that true (packages/bazel-rust-toolchain.nix); the Bazel
# checks that merely analyse would pass without it.
{
  runCommandCC,
  bazelRustToolchain,
}:
runCommandCC "rattle-bazel-rust-toolchain-runs" {} ''
  rustc=${bazelRustToolchain}/bin/rustc
  "$rustc" -vV | tee version
  grep -q '^commit-date: ' version
  grep -q '^release: .*-nightly$' version
  printf 'fn main() { println!("hello from the Bazel toolchain"); }\n' > hello.rs
  "$rustc" -Clink-arg=-fuse-ld=bfd -o hello hello.rs
  ./hello | tee hello.out
  grep -qx 'hello from the Bazel toolchain' hello.out
  mkdir -p "$out"
  cp version hello.out "$out/"
''
