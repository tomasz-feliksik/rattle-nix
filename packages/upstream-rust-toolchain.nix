# What upstream's rattle/MODULE.bazel tells rules_rust about Rust, read at
# evaluation time so that nothing here restates it:
#
#   block     the `rust = use_extension(…)` line and the `rust.toolchain(…)`
#             call, verbatim, for a downstream root's MODULE.bazel (rules_rust
#             reads toolchain settings only from the root module)
#   date      the nightly's date, "2026-08-15"
#   archives  the x86-64 Linux component archives rules_rust downloads, each
#             { name, url, sha256 } with upstream's own hash
#
# Upstream names the same nightly twice, in MODULE.bazel for Bazel and in
# antt/rust-toolchain.toml for Cargo; the assertion keeps Cargo's AnTT and
# Bazel's on one compiler release.
{
  lib,
  rattle-src,
}: let
  module = builtins.readFile "${rattle-src}/rattle/MODULE.bazel";
  lines = lib.splitString "\n" module;

  indexOf = line: let
    found = lib.lists.findFirstIndex (l: l == line) null lines;
  in
    if found == null
    then throw "upstream-rust-toolchain: no line '${line}' in rattle/MODULE.bazel"
    else found;

  start = indexOf ''rust = use_extension("@rules_rust//rust:extensions.bzl", "rust")'';
  # The call closes at the first line that is exactly ")" after its opening.
  callLines = lib.drop start lines;
  end = lib.lists.findFirstIndex (l: l == ")") null callLines;
  block =
    if end == null
    then throw "upstream-rust-toolchain: rust.toolchain( is never closed in rattle/MODULE.bazel"
    else lib.concatStringsSep "\n" (lib.take (end + 1) callLines) + "\n";

  matchOne = regex: let
    hits = lib.filter (m: m != null) (map (builtins.match regex) lines);
  in
    if lib.length hits == 1
    then lib.head hits
    else throw "upstream-rust-toolchain: expected one line matching ${regex} in rattle/MODULE.bazel, found ${toString (lib.length hits)}";

  date = lib.head (matchOne ''[[:space:]]*versions = \["nightly/([0-9-]+)"],'');
  urlTemplate = lib.head (matchOne ''[[:space:]]*urls = \["([^"]+)"],'');

  archives =
    map (m: let
      key = lib.head m;
    in {
      name = lib.elemAt m 1;
      url = lib.replaceStrings ["{}"] [key] urlTemplate;
      sha256 = lib.elemAt m 2;
    }) (lib.filter (m: m != null) (map (builtins.match
        ''[[:space:]]*"(${date}/([a-z-]+)-nightly-x86_64-unknown-linux-gnu)\.tar\.gz": "([0-9a-f]{64})",'')
      lines));

  cargoChannel = (builtins.fromTOML (builtins.readFile "${rattle-src}/antt/rust-toolchain.toml")).toolchain.channel;
in
  assert lib.assertMsg (lib.hasInfix "rust.toolchain(" block) "upstream-rust-toolchain: the block holds no rust.toolchain call";
  assert lib.assertMsg (cargoChannel == "nightly-${date}")
  "upstream names two nightlies: rattle/MODULE.bazel nightly/${date}, antt/rust-toolchain.toml ${cargoChannel}";
  assert lib.assertMsg (lib.all (n: lib.any (a: a.name == n) archives) ["rustc" "rust-std"])
  "upstream-rust-toolchain: no rustc or rust-std archive for x86_64-unknown-linux-gnu in rattle/MODULE.bazel"; {
    inherit block date archives;
  }
