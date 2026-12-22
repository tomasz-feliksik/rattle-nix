# Bazel's repository cache for upstream Rattle, assembled from per-file Nix
# fetchers (docs/bazel-offline-deps.md § 4). Every entry of bazel-deps.json is
# one fixed-output `fetchurl`, checked against a hash upstream records; the
# cache itself is an ordinary derivation, so no Bazel run ever sits inside a
# fixed-output hash.
#
# Layout (Bazel 9): content_addressable/sha256/<hex>/file, plus an empty
# id-<sha256(url)> marker. Registry module archives carry a canonical ID and
# are ignored without that marker (measured: docs/bazel-offline-deps.md § 4);
# for the other downloads the marker is inert. Bazel wants the cache writable,
# so a user copies it (`cp -rL`) before pointing --repository_cache at it.
#
# Regenerate the list with `just bazel-deps-update`.
{
  lib,
  fetchurl,
  runCommand,
}: let
  deps = lib.importJSON ./bazel-deps.json;

  # A store name may not contain every URL character; keep it readable.
  storeName = url: let
    base = lib.last (lib.splitString "/" url);
  in
    "bazel-dep-" + lib.strings.sanitizeDerivationName base;

  entry = dep: let
    file = fetchurl {
      inherit (dep) url sha256;
      name = storeName dep.url;
    };
    dir = "$out/content_addressable/sha256/${dep.sha256}";
  in ''
    mkdir -p "${dir}"
    ln -sfn ${file} "${dir}/file"
    touch "${dir}/id-${builtins.hashString "sha256" dep.url}"
  '';
in
  runCommand "rattle-bazel-repository-cache" {
    passthru = {inherit deps;};
  } ''
    mkdir -p "$out/content_addressable/sha256"
    ${lib.concatMapStrings entry deps}
    test "$(ls "$out/content_addressable/sha256" | wc -l)" -eq ${toString (lib.length (lib.unique (map (d: d.sha256) deps)))}
  ''
